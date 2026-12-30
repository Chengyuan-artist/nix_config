#!/usr/bin/env bash
#
# sync-etc.sh — 将仓库中的系统配置文件同步到 /etc
#
# 目录约定:
#   arch/etc/<path>                  通用系统配置 -> /etc/<path>
#   arch/hosts/<hostname>/etc/<path> 可选的主机差异覆盖（同名文件覆盖通用配置）
#
# 设计说明:
#   * 使用 `install -Dm644` 复制为 root:root 真文件，而不是软链接到 $HOME，
#     避免系统服务权限校验失败或开机早期 $HOME 不可用。
#   * 幂等：内容一致则跳过；覆盖已有不同文件前原地备份为 .<timestamp>.backup。
#
# 用法:
#   scripts/sync-etc.sh [--dry-run] [--host <name>] [--help]
#
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON_DIR="$REPO_DIR/arch/etc"
HOST_NAME="$(uname -n)"
BACKUP_SUFFIX=".$(date +%Y%m%d-%H%M%S).backup"
DRY_RUN=0

while (( $# > 0 )); do
  case "$1" in
    -n|--dry-run) DRY_RUN=1; shift ;;
    --host) HOST_NAME="${2:?--host 需要指定主机名}"; shift 2 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

HOST_DIR="$REPO_DIR/arch/hosts/$HOST_NAME/etc"
SUDO=()
(( EUID != 0 )) && SUDO=(sudo)

say() { printf '  %s\n' "$*"; }
run_root() {
  if (( DRY_RUN )); then
    printf '  [dry-run]'
    printf ' %q' "${SUDO[@]}" "$@"
    printf '\n'
  else
    "${SUDO[@]}" "$@"
  fi
}

# 收集待同步文件（主机目录覆盖通用目录）
declare -A FILES=()
collect_dir() {
  local base="$1"
  [[ -d "$base" ]] || return 0
  local file rel
  while IFS= read -r -d '' file; do
    rel="${file#"$base"/}"
    FILES["$rel"]="$file"
  done < <(find "$base" -type f -print0)
}

collect_dir "$COMMON_DIR"
collect_dir "$HOST_DIR"

if (( ${#FILES[@]} == 0 )); then
  echo "未找到可同步的文件（检查 $COMMON_DIR）。"
  exit 0
fi

printf '仓库:     %s\n' "$REPO_DIR"
printf '主机:     %s\n' "$HOST_NAME"
(( DRY_RUN )) && printf '模式:     dry-run（不实际修改）\n'
printf '\n'

BACKUPS=()
while IFS= read -r rel; do
  src="${FILES[$rel]}"
  dst="/etc/$rel"

  if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s -- "$src" "$dst"; then
    say "已就绪: $dst"
    continue
  fi

  if [[ -e "$dst" || -L "$dst" ]]; then
    backup="${dst}${BACKUP_SUFFIX}"
    say "备份并更新: $dst （备份为 $(basename -- "$backup")）"
    run_root mv -- "$dst" "$backup"
    BACKUPS+=("$backup")
  else
    say "安装: $dst"
  fi

  run_root install -Dm644 -- "$src" "$dst"
done < <(printf '%s\n' "${!FILES[@]}" | sort)

printf '\n完成。\n'
if (( ! DRY_RUN )) && (( ${#BACKUPS[@]} > 0 )); then
  printf '被覆盖的原文件已就地备份：\n'
  printf '  %s\n' "${BACKUPS[@]}"
fi
