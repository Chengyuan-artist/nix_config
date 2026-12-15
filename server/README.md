# Pi Web 公网入口

入口：`https://pi.mugicha.moe`；认证：`https://auth.mugicha.moe`。
请求路径：Caddy → Authelia 密码 + TOTP → 本机回环转发 13041 →
Tailscale HTTP CONNECT 1056 → `100.81.162.24:30141` → 本机 pi Web。

`server/default.nix` 是 aliyunsz 的 Home Manager 入口；`usr/default.nix`
是 archkxh 的入口。不要在本机激活 server profile。

## 1. DNS 与防火墙

在 mugicha.moe 的 DNS 管理后台增加：

| 类型 | 名称 | 值 | TTL |
|---|---|---|---|
| A | pi | 120.24.242.168 | 300 或自动 |
| A | auth | 120.24.242.168 | 300 或自动 |

如果 DNS 托管在 Cloudflare，初次部署选择“仅 DNS”（灰云）。不需要修改根域名、
添加通配符、MX 或 AAAA。已有同名错误 AAAA 记录需移除。
如果已有 CAA 限制，需允许 `letsencrypt.org`。

阿里云安全组和服务器防火墙允许公网 TCP 80、443。UDP 443 可选（HTTP/3）。
保留现有 SSH 和 Tailscale 端口。不要开放 9091、13041、2020 或 30141。
Caddy 自动申请和续期 HTTPS 证书；80 用于证书验证和跳转 HTTPS。

## 2. 服务器准备与密钥

把本仓库修改同步到 aliyunsz 的 `~/.config/nixpkgs` 后，在服务器以 zcy 执行。
若希望服务器直接从 Cachix 拉取 `mihomo-tui` 等自建包（避免在 VPS 本地编译 Rust），先按根目录 `README.md` 的 Cachix 章节在服务器 `/etc/nix/nix.conf` 写入 `extra-substituters` / `extra-trusted-public-keys` 并重启 `nix-daemon`。
密钥文件不进入 Git 或 Nix store。不要覆盖已有 secrets.env：storage 加密密钥丢失
会导致已注册 TOTP 等加密数据无法恢复。

```bash
cd ~/.config/nixpkgs
. ./scripts/main.sh
install -d -m 700 ~/.config/pi-gateway/private ~/.local/share/pi-gateway
# 只在首次安装时执行；使用 noclobber 防止覆盖旧密钥。
(
  umask 077
  set -C
  {
    printf 'AUTHELIA_SESSION_SECRET=%s\n' "$(openssl rand -hex 32)"
    printf 'AUTHELIA_STORAGE_ENCRYPTION_KEY=%s\n' "$(openssl rand -hex 32)"
    printf 'AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET=%s\n' "$(openssl rand -hex 32)"
  } > ~/.config/pi-gateway/private/secrets.env
)
# 交互输入新的 Authelia 登录密码；不要把明文写在命令行。
nix-shell '<nixpkgs>' -p authelia --run 'authelia crypto hash generate argon2'
```

用生成的 `$argon2id$...` 完整摘要创建
`~/.config/pi-gateway/private/users.yml`（替换摘要和邮箱）：

```yaml
users:
  zcy:
    displayname: Chengyuan
    password: '$argon2id$替换为完整摘要'
    email: '替换为你的真实邮箱'
    groups: []
```

```bash
chmod 600 ~/.config/pi-gateway/private/users.yml
home-manager switch -f ./server
sudo loginctl enable-linger zcy
systemctl --user restart pi-gateway-auth pi-gateway-upstream
systemctl --user status pi-gateway-auth pi-gateway-upstream
```

此版本采用 Authelia 文件通知器，不需要 SMTP：注册 TOTP、重置密码时，验证链接
写入服务器 `~/.local/share/pi-gateway/notifications.txt`，仅通过 SSH 查看。
它不会真的发邮件。登录 auth 域名后选择注册一次性密码，触发通知，再在服务器
查看该文件，打开验证链接并用验证器扫描二维码。不要公开通知文件。
备份 private 目录和 state 目录（SQLite 备份应在停服务或使用 SQLite backup 时进行）。

## 3. 本机仅允许回环与 Tailscale

本机现有 `/usr/bin/pi-web`、`pi-web.service` 和密码文件继续使用。
新增 `usr/pi-web-ingress.nix` 提供 systemd drop-in 和 Tailscale Serve 服务。
以下重启会中断当前 pi Web 连接，请从独立终端执行：

```bash
cd ~/.config/nixpkgs
. ./scripts/main.sh
home-manager switch -f ./usr
systemctl --user daemon-reload
systemctl --user restart pi-web
systemctl --user restart pi-web-tailnet
tailscale-official serve status
ss -lnt | grep 30141
sudo loginctl enable-linger zcy
```

30141 应只绑定 `127.0.0.1`。Serve 使用 TCP 转发，不启用 Funnel，配置由
Tailscale 持久化保存。若 Serve 提示需要管理后台启用功能，先按照它返回的链接
处理再重启服务。保持已有 `PI_WEB_PASSWORD`，通过 Authelia 后仍需 pi Web 自身登录。

**Tailnet 策略也必须限制**：只允许 aliyunsz (`100.125.161.76`) 访问
archkxh (`100.81.162.24`) 的 TCP 30141。在 Tailscale 管理后台策略中合并此 grant：

```json
{
  "src": ["100.125.161.76"],
  "dst": ["100.81.162.24"],
  "ip": ["tcp:30141"]
}
```

这只是 `grants` 数组的一项，不要直接覆盖整个策略。
Tailscale 许可是累加的：已有 `* → *`、同用户全放行或其他覆盖此端口的规则
必须收窄，否则其他 tailnet 设备仍可直连并绕过 Authelia。保留所需 SSH 和其他
服务权限。本仓库不能替你修改 Tailscale 管理后台策略。

## 4. 启动 HTTPS 入口

确认 DNS 两条记录已生效、Authelia 正常、本机 Serve 可用，再在 aliyunsz 执行：

```bash
curl --proxy http://127.0.0.1:1056 --proxytunnel \
  --noproxy '' -I http://100.81.162.24:30141
sudo cp ~/.config/pi-gateway/pi-gateway-caddy.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now pi-gateway-caddy
sudo systemctl status pi-gateway-caddy
```

Caddy 用 zcy 用户运行，仅授予绑定低端口所需的 capability；认证和转发服务
只监听回环。若认证服务不可用，入口失败关闭，不会放行后端。
后续修改 Nix 后运行服务器 Home Manager switch，再重启两个用户服务并执行
`sudo systemctl reload pi-gateway-caddy`。若 system unit 本身变化，重新复制它并
执行 daemon-reload、restart。

## 5. 验收与回退

无需激活即可在仓库运行配置检查（使用当前 npins 固定的软件包）：

```bash
. ./scripts/main.sh
nix-build --no-out-link server/check.nix
```

它校验 Caddy/Authelia 配置、pi 域名各路径的 two_factor 策略、其他域名默认拒绝，
并构建服务器及本机相关 Home Manager 文件。

- 未登录打开 pi 域名，应跳转 auth 域名，不能看到 pi Web。
- 仅输入密码还不能访问；注册 TOTP 并输入验证码后才可进入。
- 进入后验证会话、终端/WebSocket 和模型流式输出。
- 停止 `pi-gateway-auth` 后用无痕窗口访问应失败，不能进入后端；随后恢复服务。
- 从非授权 tailnet 设备访问本机 30141 应失败；从 aliyunsz 访问应成功。
- 日志：`journalctl --user -u pi-gateway-auth -u pi-gateway-upstream`，
  `sudo journalctl -u pi-gateway-caddy`。

关闭公网入口：`sudo systemctl disable --now pi-gateway-caddy`。
关闭本机 tailnet 入口：先停用 pi-web-tailnet 服务，然后执行
`tailscale-official serve --tcp=30141 off`；仅停止 oneshot 服务不会清除 Serve 持久配置。
移除 Nix 模块后重新 switch，检查旧 drop-in 是否已删除并重启 pi-web。
