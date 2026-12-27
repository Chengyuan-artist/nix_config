# 自建 AGY 包装脚本（sub2）。文件名必须是 agy：T3 Code 只接受这个名字。
# 只允许官方 agy 连接本站；其余主机（谷歌 userinfo、遥测、aicode 等）一律交给本机
# 无人监听的端口，连接直接失败。agy acp（T3 Code）自动加上 --cloud_code_endpoint 与
# --disable_telemetry；终端里直接运行时用 CLOUD_CODE_URL 指向本站，令牌是
# ~/.gemini/antigravity-cli/antigravity-oauth-token（终端版只读这一处）。

DEFAULT_ENDPOINT='https://i.ai901.top/antigravity/ccpa/w1'
CCPA_ENDPOINT="${AGY_SUB2_CCPA_ENDPOINT:-$DEFAULT_ENDPOINT}"
BLOCK_PORT="${AGY_SUB2_BLOCK_PORT:-9}"

resolve() { readlink -f "$1" 2>/dev/null || printf '%s\n' "$1"; }
SELF="$(resolve "$0")"
AGY_BIN="${AGY_REAL_BIN:-}"
if [[ -z "$AGY_BIN" ]]; then
    IFS=: read -r -a search_dirs <<<"${PATH:-}:$HOME/.local/bin"
    for dir in "${search_dirs[@]}"; do
        [[ -n "$dir" && -x "$dir/agy" && ! -d "$dir/agy" ]] || continue
        [[ "$(resolve "$dir/agy")" == "$SELF" ]] && continue
        AGY_BIN="$dir/agy"
        break
    done
fi
if [[ -z "$AGY_BIN" || "$(resolve "$AGY_BIN")" == "$SELF" ]]; then
    echo "agy (sub2): 找不到官方 agy；请用环境变量 AGY_REAL_BIN 指定它的路径" >&2
    exit 127
fi

if (exec 3<>"/dev/tcp/127.0.0.1/$BLOCK_PORT") 2>/dev/null; then
    echo "agy (sub2): 127.0.0.1:$BLOCK_PORT 上有程序在监听，无法保证拦截直连谷歌的请求，已拒绝启动；可用 AGY_SUB2_BLOCK_PORT 换一个空闲端口" >&2
    exit 1
fi

CCPA_HOST="${CCPA_ENDPOINT#*://}"
CCPA_HOST="${CCPA_HOST%%/*}"
CCPA_HOST="${CCPA_HOST%%:*}"
BLOCK_PROXY="http://127.0.0.1:$BLOCK_PORT"
export HTTPS_PROXY="$BLOCK_PROXY" https_proxy="$BLOCK_PROXY" HTTP_PROXY="$BLOCK_PROXY" http_proxy="$BLOCK_PROXY"
export NO_PROXY="$CCPA_HOST" no_proxy="$CCPA_HOST"
unset ALL_PROXY all_proxy GEMINI_API_KEY GOOGLE_API_KEY GOOGLE_GEMINI_BASE_URL

if [[ $# -gt 0 && "$1" == "acp" ]]; then
    shift
    has_endpoint=0
    has_telemetry=0
    for arg in "$@"; do
        case "$arg" in
            --cloud_code_endpoint|--cloud_code_endpoint=*|-cloud_code_endpoint|-cloud_code_endpoint=*) has_endpoint=1 ;;
            --disable_telemetry|--disable_telemetry=*|-disable_telemetry|-disable_telemetry=*|--disable-telemetry|--disable-telemetry=*) has_telemetry=1 ;;
        esac
    done
    extra=()
    [[ $has_endpoint -eq 1 ]] || extra+=(--cloud_code_endpoint "$CCPA_ENDPOINT")
    [[ $has_telemetry -eq 1 ]] || extra+=(--disable_telemetry)
    exec "$AGY_BIN" acp ${extra[@]+"${extra[@]}"} "$@"
fi

case "${1:-}" in
    --version|-v|--help|-h|help|changelog) exec "$AGY_BIN" "$@" ;;
esac
# 终端版 agy：只用文件里的本站令牌（不读系统钥匙串），令牌不是本站的就拒绝启动，免得把谷歌
# 令牌发给本站，或把本站密钥发给谷歌。
TOKEN_FILE="$HOME/.gemini/antigravity-cli/antigravity-oauth-token"
if ! grep -q 'sub2-synthetic-refresh-token' "$TOKEN_FILE" 2>/dev/null; then
    echo "agy (sub2): $TOKEN_FILE 不是本站的令牌。请先备份原文件，再把配置包里的 antigravity-oauth-token 复制过去（权限 600）。" >&2
    exit 1
fi
export CLOUD_CODE_URL="$CCPA_ENDPOINT" AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1 AGY_CLI_DISABLE_AUTO_UPDATE=1
exec "$AGY_BIN" "$@"
