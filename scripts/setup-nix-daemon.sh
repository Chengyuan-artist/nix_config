#!/usr/bin/env bash
#
# setup-nix-daemon.sh — 配置本机 nix-daemon 的 Cachix 缓存与 HTTP 代理
#
# 功能:
#   1. 向 /etc/nix/nix.conf 幂等写入 zcy Cachix 缓存地址与公钥
#   2. 为 nix-daemon 配置代理环境变量（macOS: launchd plist；Linux: systemd drop-in）
#   3. 重载 nix-daemon 使配置立即生效
#
# 用法:
#   scripts/setup-nix-daemon.sh [--dry-run] [--proxy <url>] [--no-proxy] [--help]
#
#   -n, --dry-run       只打印将要执行的操作，不实际修改
#   --proxy <url>       设置 nix-daemon 代理地址（默认 http://127.0.0.1:7890）
#   --no-proxy          移除 nix-daemon 代理配置
#   -h, --help          显示此帮助信息
#
set -euo pipefail

NIX_CONF="/etc/nix/nix.conf"
CACHIX_URL="https://zcy.cachix.org"
CACHIX_KEY="zcy.cachix.org-1:hvFMRHMAoP3iVREOZtyGNBkVezGULv1CTvdLJfe+5QI="

PROXY_URL="http://127.0.0.1:7890"
NO_PROXY_VAL="127.0.0.1,localhost"
REMOVE_PROXY=0
DRY_RUN=0

DARWIN_PLIST="/Library/LaunchDaemons/org.nixos.nix-daemon.plist"
PLIST_BUDDY="/usr/libexec/PlistBuddy"
SYSTEMD_DROPIN="/etc/systemd/system/nix-daemon.service.d/proxy.conf"

while (( $# > 0 )); do
  case "$1" in
    -n|--dry-run) DRY_RUN=1; shift ;;
    --proxy) PROXY_URL="${2:?--proxy 需要指定代理地址}"; shift 2 ;;
    --no-proxy) REMOVE_PROXY=1; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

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

append_nix_conf_line() {
  local line="$1"
  local pattern="$2"
  if [[ -f "$NIX_CONF" ]] && grep -Fq -- "$pattern" "$NIX_CONF"; then
    say "已存在: $pattern"
    return 0
  fi
  say "追加到 $NIX_CONF: $line"
  if (( DRY_RUN )); then
    printf '  [dry-run] append %q to %s\n' "$line" "$NIX_CONF"
  else
    "${SUDO[@]}" mkdir -p -- "$(dirname -- "$NIX_CONF")"
    printf '%s\n' "$line" | "${SUDO[@]}" tee -a "$NIX_CONF" >/dev/null
  fi
  CHANGED_NIX_CONF=1
}

configure_cachix() {
  printf '[1/3] 配置 Cachix 缓存 (%s)\n' "$NIX_CONF"
  append_nix_conf_line "extra-substituters = $CACHIX_URL" "$CACHIX_URL"
  append_nix_conf_line "extra-trusted-public-keys = $CACHIX_KEY" "$CACHIX_KEY"
}

plist_has() {
  "$PLIST_BUDDY" -c "Print $1" "$DARWIN_PLIST" >/dev/null 2>&1
}

plist_set_string() {
  local key="$1"
  local val="$2"
  if plist_has "$key"; then
    local cur
    cur="$("$PLIST_BUDDY" -c "Print $key" "$DARWIN_PLIST")"
    if [[ "$cur" == "$val" ]]; then
      say "已就绪: $key = $val"
      return 0
    fi
    say "更新: $key = $val"
    run_root "$PLIST_BUDDY" -c "Set $key $val" "$DARWIN_PLIST"
  else
    say "添加: $key = $val"
    run_root "$PLIST_BUDDY" -c "Add $key string $val" "$DARWIN_PLIST"
  fi
  CHANGED_DAEMON=1
}

configure_proxy_darwin() {
  if [[ ! -f "$DARWIN_PLIST" ]]; then
    echo "错误：未找到 $DARWIN_PLIST，无法配置 macOS nix-daemon。" >&2
    exit 1
  fi

  if (( REMOVE_PROXY )); then
    if plist_has ":EnvironmentVariables"; then
      say "移除 $DARWIN_PLIST 中的 EnvironmentVariables"
      run_root "$PLIST_BUDDY" -c "Delete :EnvironmentVariables" "$DARWIN_PLIST"
      CHANGED_DAEMON=1
    else
      say "已无代理配置，跳过"
    fi
    return 0
  fi

  if ! plist_has ":EnvironmentVariables"; then
    say "创建 :EnvironmentVariables 字典"
    run_root "$PLIST_BUDDY" -c "Add :EnvironmentVariables dict" "$DARWIN_PLIST"
    CHANGED_DAEMON=1
  fi

  plist_set_string ":EnvironmentVariables:http_proxy" "$PROXY_URL"
  plist_set_string ":EnvironmentVariables:https_proxy" "$PROXY_URL"
  plist_set_string ":EnvironmentVariables:no_proxy" "$NO_PROXY_VAL"
}

configure_proxy_linux() {
  if (( REMOVE_PROXY )); then
    if [[ -f "$SYSTEMD_DROPIN" ]]; then
      say "移除 $SYSTEMD_DROPIN"
      run_root rm -f -- "$SYSTEMD_DROPIN"
      CHANGED_DAEMON=1
    else
      say "已无代理配置，跳过"
    fi
    return 0
  fi

  local content
  content="$(printf '[Service]\nEnvironment="http_proxy=%s"\nEnvironment="https_proxy=%s"\nEnvironment="no_proxy=%s"\n' \
    "$PROXY_URL" "$PROXY_URL" "$NO_PROXY_VAL")"

  if [[ -f "$SYSTEMD_DROPIN" ]] && [[ "$(cat "$SYSTEMD_DROPIN")" == "$content" ]]; then
    say "已就绪: $SYSTEMD_DROPIN"
    return 0
  fi

  say "写入 $SYSTEMD_DROPIN"
  if (( DRY_RUN )); then
    printf '  [dry-run] write %s\n' "$SYSTEMD_DROPIN"
  else
    "${SUDO[@]}" mkdir -p -- "$(dirname -- "$SYSTEMD_DROPIN")"
    printf '%s\n' "$content" | "${SUDO[@]}" tee "$SYSTEMD_DROPIN" >/dev/null
  fi
  CHANGED_DAEMON=1
}

reload_daemon() {
  printf '[3/3] 重载 nix-daemon\n'
  if (( ! CHANGED_NIX_CONF && ! CHANGED_DAEMON )); then
    say "配置无变化，无需重启 nix-daemon"
    return 0
  fi

  case "$(uname -s)" in
    Darwin)
      if (( CHANGED_DAEMON )); then
        say "bootout + bootstrap $DARWIN_PLIST"
        if (( DRY_RUN )); then
          run_root launchctl bootout system "$DARWIN_PLIST"
          run_root launchctl bootstrap system "$DARWIN_PLIST"
        else
          "${SUDO[@]}" launchctl bootout system "$DARWIN_PLIST" 2>/dev/null || true
          "${SUDO[@]}" launchctl bootstrap system "$DARWIN_PLIST"
        fi
      else
        say "kickstart system/org.nixos.nix-daemon"
        run_root launchctl kickstart -k system/org.nixos.nix-daemon
      fi
      ;;
    Linux)
      run_root systemctl daemon-reload
      run_root systemctl restart nix-daemon
      ;;
    *)
      echo "不支持的系统: $(uname -s)" >&2
      exit 1
      ;;
  esac
}

CHANGED_NIX_CONF=0
CHANGED_DAEMON=0

printf '系统:     %s\n' "$(uname -s)"
if (( REMOVE_PROXY )); then
  printf '代理:     移除\n'
else
  printf '代理:     %s\n' "$PROXY_URL"
fi
(( DRY_RUN )) && printf '模式:     dry-run（不实际修改）\n'
printf '\n'

configure_cachix

printf '[2/3] 配置 nix-daemon 代理\n'
case "$(uname -s)" in
  Darwin) configure_proxy_darwin ;;
  Linux)  configure_proxy_linux ;;
  *) echo "不支持的系统: $(uname -s)" >&2; exit 1 ;;
esac

reload_daemon

printf '\n完成。可用以下命令验证：\n'
printf '  nix --extra-experimental-features nix-command config show | grep -E "substituters|trusted-public-keys"\n'
if [[ "$(uname -s)" == "Darwin" ]]; then
  printf '  sudo launchctl print system/org.nixos.nix-daemon | grep -A 5 "environment ="\n'
else
  printf '  systemctl show -p Environment nix-daemon\n'
fi
