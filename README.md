# 我的nix配置

目前我使用nix和home-manager管理kitty、noctalia配置，neovim，字体以及其他用户态非gui应用。
系统态以及gui应用使用archlinux的包管理器管理，niri配置文件放入本仓库中使用git管理。

## nix包管理
首先安装nix，参考[nixos/download](https://nixos.org/download/)。
（如果使用archlinux则直接使用pacman安装nix即可）

添加nixpkgs和home mananger源，注意保持二者的版本一致：
```bash
nix-channel --add https://nixos.org/channels/nixos-26.05 nixpkgs
nix-channel --add https://github.com/nix-community/home-manager/archive/release-26.05.tar.gz home-manager
```

安装home-manager:
```bash
nix-shell '<home-manager>' -A install
```

下载我的nix配置：
```bash
git clone https://github.com/Chengyuan-artist/nix_config.git ~/.config/nixpkgs 
```

在home-manager配置中添加配置路径：
```bash
vim ~/.config/home-manager/home.nix
```
内容例如：
```nix
{
	imports = [/home/zcy/.config/nixpkgs/usr];
}
```

最后部署配置：
```bash
home-manager switch
```

## Cachix 二进制缓存

自定义包（如 `mihomo-tui`）已通过 `modules/cachix-push.nix` 登记到 `cachix_packages`。在 [cachix.org](https://app.cachix.org) 创建缓存后按以下三步启用：

1. 在 `modules/cachix-push.nix` 中将 `cachix_name` 的默认值改为你的缓存名。
2. 在任一推送机生成凭据并放入 Syncthing 同步目录（`home-manager switch` 会以 out-of-store 软链暴露到 `~/.config/cachix/cachix.dhall`，不会将密钥复制进 `/nix/store`）：
   ```bash
   install -d -m 700 ~/Gist/cachix
   cachix -c ~/Gist/cachix/cachix.dhall authtoken --stdin
   chmod 600 ~/Gist/cachix/cachix.dhall
   ```
3. 在每台需要**拉取**缓存的机器上以 root 追加 `/etc/nix/nix.conf` 并重启 `nix-daemon`（非 NixOS 下仅写 `~/.config/nix/nix.conf` 会被 daemon 忽略）：
   ```ini
   extra-substituters = https://<cache-name>.cachix.org
   extra-trusted-public-keys = <cache-name>.cachix.org-1:<PUBLIC_KEY>
   ```
   ```bash
   sudo systemctl restart nix-daemon
   ```

## Archlinux配置

完成archlinux的基本安装，参考[archwiki](https://wiki.archlinux.org/title/Installation_guide)。

在仓库根目录下，从文件列表安装软件包（root权限）：
```bash
pacman -S --needed - < arch/pacman.txt
```

(备忘：sudo -> wheel分组, greetd配置 -> enable，蓝牙 -> enable bluetooth)。

同步系统级 `/etc` 配置（将 `arch/etc/` 复制到 `/etc/`，如需按主机名覆盖可放在 `arch/hosts/<hostname>/etc/`）：
```bash
# 预览变更
scripts/sync-etc.sh --dry-run

# 实际同步（需要 sudo）
scripts/sync-etc.sh
```

安装yay，参考[github/yay](https://github.com/Jguer/yay):
```bash
sudo pacman -S --needed git base-devel
git clone https://aur.archlinux.org/yay-bin.git
cd yay-bin
makepkg -si
```

从文件列表安装AUR软件包：
```bash
yay -S --needed - < arch/yay.txt
```

若此后安装了新的软件包，使用`scripts/update-arch-packages.sh`更新`arch/pacman.txt`和`arch/yay.txt`。

按照[上述配置](#nix包管理)完成nix包的安装。

### niri+noctalia

使用`scripts/link-dotfiles.sh`为niri配置建立指向仓库的软链接（noctalia配置由home-manager的`usr/gui/noctalia`生成到`~/.config/noctalia/config.toml`）。

让noctalia随niri启动：
```bash
install -d ~/.config/systemd/user
sed 's/^# WantedBy=niri.service/WantedBy=niri.service/' /usr/share/noctalia/assets/noctalia.service > ~/.config/systemd/user/noctalia.service
systemctl --user daemon-reload
systemctl --user enable --now noctalia.service
```

## macOS配置

`mac/default.nix` 是 macOS（Apple Silicon `aarch64-darwin`）的 Home Manager 入口，导入 `usr/basic.nix` 以及跨平台模块（`nvim-ext`、`yazi`、`fzf`、`npins`、`kitty` 与常用 CLI 工具），不包含 Wayland/Niri/systemd 等 Linux 专用配置。

安装 Nix 与 Home Manager 后，将本仓库克隆到 `~/.config/nixpkgs` 并部署：
```bash
cd ~/.config/nixpkgs
. ./scripts/main.sh
home-manager switch -f ./mac
```

或在 `~/.config/home-manager/home.nix` 中导入，并按需覆写用户名、主目录或将 Kitty 改为 Homebrew 管理：
```nix
{
  imports = [ ~/.config/nixpkgs/mac ];
  # home.username = "...";
  # home.homeDirectory = "/Users/...";
  # programs.kitty.package = null;
}
```

> 说明：
> - 首次部署后待 Syncthing 同步完 `~/Gist`（含 `mihomo/base.json`、`Data/pi`、`Vault/pi`、`cachix/cachix.dhall`），再执行一次 `home-manager switch` 即可自动链接对应配置与凭据。
> - `clash`、`syncthing` 与 `tailscaled-official` 在 macOS 上通过 `launchd` 用户代理自启，日志位于 `~/Library/Logs/`。
> - 如需在 macOS 拉取 Cachix 缓存，修改 `/etc/nix/nix.conf` 后重启 daemon：`sudo launchctl kickstart -k system/org.nixos.nix-daemon`。
