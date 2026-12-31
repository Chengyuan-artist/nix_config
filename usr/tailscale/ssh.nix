{ config, lib, pkgs, ... }:
let
  socketPath = "/tmp/tailscale-official.sock";
  httpPort = toString config.my.tailscale.instances.official.httpPort;

  # tailscaled-official runs in userspace networking mode:
  # 1. Resolve `tso.<name>` dynamically via `tailscale status --json` (matching
  #    short MagicDNS name, full MagicDNS name, or HostName, case-insensitively)
  #    so new tailnet peers work without maintaining a static device list.
  # 2. CONNECT to this node's own Tailscale IP hangs instead of hairpinning back
  #    to local sshd, so detect self IPs at runtime and connect to loopback.
  # 3. Forward remote tailnet peers through tailscaled-official's HTTP CONNECT proxy.
  tailscaleOfficialSshProxy = pkgs.writeShellScriptBin "tailscale-official-ssh-proxy" ''
    set -eu

    raw_host="$1"
    port="$2"
    lookup="''${raw_host#tso.}"

    is_ipv4() {
      case "$1" in
        *[!0-9.]*|""|.*|*.) return 1 ;;
        *.*.*.*)
          local IFS=.
          set -- $1
          [ "$#" -eq 4 ] || return 1
          for o in "$@"; do
            [ -n "$o" ] && [ "$o" -le 255 ] 2>/dev/null || return 1
          done
          return 0
          ;;
        *) return 1 ;;
      esac
    }

    target_ip=""
    if is_ipv4 "$lookup" || case "$lookup" in *:*) true ;; *) false ;; esac; then
      target_ip="$lookup"
    else
      status_json="$(${pkgs.coreutils}/bin/timeout 3s ${pkgs.tailscale}/bin/tailscale --socket ${socketPath} status --json 2>/dev/null || true)"
      if [ -z "$status_json" ]; then
        echo "tailscale-official-ssh-proxy: failed to query ${socketPath} (is tailscaled-official running?)" >&2
        exit 1
      fi

      target_ip="$(printf '%s' "$status_json" | ${pkgs.jq}/bin/jq -r --arg q "$lookup" '
        ($q | ascii_downcase | sub("\\.$"; "")) as $needle
        | [.Self, ((.Peer // {}) | .[])]
        | map(select(. != null))
        | (
            map(select((.DNSName // "" | ascii_downcase | sub("\\.$"; "") | split(".")[0]) == $needle))
            + map(select((.DNSName // "" | ascii_downcase | sub("\\.$"; "")) == $needle))
            + map(select((.HostName // "" | ascii_downcase) == $needle))
          )
        | .[0]
        | ((.TailscaleIPs // []) | map(select(contains(":") | not)) | .[0])
          // ((.TailscaleIPs // []) | .[0])
          // empty
      ')"

      if [ -z "$target_ip" ]; then
        echo "tailscale-official-ssh-proxy: unknown tailscale peer '$lookup'" >&2
        exit 1
      fi
    fi

    self_ips="$(${pkgs.coreutils}/bin/timeout 2s ${pkgs.tailscale}/bin/tailscale --socket ${socketPath} ip 2>/dev/null || true)"
    for ip in $self_ips; do
      if [ "$target_ip" = "$ip" ]; then
        case "$target_ip" in
          *:*) exec ${pkgs.netcat}/bin/nc ::1 "$port" ;;
          *) exec ${pkgs.netcat}/bin/nc 127.0.0.1 "$port" ;;
        esac
      fi
    done

    exec ${pkgs.netcat}/bin/nc -X connect -x 127.0.0.1:${httpPort} "$target_ip" "$port"
  '';

  tailscaleOfficialProxyBlock = {
    ServerAliveInterval = 60;
    ProxyCommand = "${tailscaleOfficialSshProxy}/bin/tailscale-official-ssh-proxy %h %p";
  };

  # Exact RFC 6598 CGNAT range used by Tailscale (100.64.0.0/10 -> 100.64..127.*).
  # OpenSSH Host patterns only support `*` and `?` (not `[...]`), so expand octets explicitly.
  mkCgnatPattern = from: to:
    lib.concatMapStringsSep " " (n: "100.${toString n}.*") (lib.range from to);
in {
  home.packages = [
    tailscaleOfficialSshProxy
  ];

  programs.ssh.settings = {
    "tso.*" = tailscaleOfficialProxyBlock;
    "${mkCgnatPattern 64 99}" = tailscaleOfficialProxyBlock;
    "${mkCgnatPattern 100 127}" = tailscaleOfficialProxyBlock;
  };

  programs.zsh.initContent = lib.mkAfter ''
    # Register kitten completion upfront so `alias ssh="kitten ssh"` completes
    # via _kitty -> _normal -p ssh -> _ssh without requiring `kitty <Tab>` first.
    if (( $+commands[kitten] && $+functions[compdef] )); then
      if autoload +X _kitty 2>/dev/null && [[ ''${functions[_kitty]:-} == *'compdef _kitty kitten'* ]]; then
        _kitty
      fi
      compdef _kitty kitten
    fi

    _tailscale_official_ssh_hosts() {
      local -a ts_hosts
      ts_hosts=( ''${(f)"$(${pkgs.coreutils}/bin/timeout 1s ${pkgs.tailscale}/bin/tailscale --socket ${socketPath} status --json 2>/dev/null \
        | ${lib.getExe pkgs.jq} -r '
            [.Self, ((.Peer // {}) | .[])]
            | map(select(. != null))
            | map({
                name: (.DNSName // "" | sub("\\.$"; "") | split(".")[0]),
                ip: (((.TailscaleIPs // []) | map(select(contains(":") | not)) | .[0]) // ((.TailscaleIPs // []) | .[0]) // ""),
                online: (.Online // false)
              })
            | map(select(.name != ""))
            | unique_by(.name)
            | sort_by((if .online then 0 else 1 end), .name)
            | .[]
            | "tso.\(.name):\(.ip) (\(if .online then "online" else "offline" end))"
          ' 2>/dev/null)"} )
      (( ''${#ts_hosts} )) || return 1

      # Preserve suffix options such as `-r:` / `-S:` from scp/sftp while letting
      # `_describe` manage its own group/explanation flags cleanly.
      local -a extra_opts
      local opt
      while (( $# )); do
        opt="$1"
        shift
        case "$opt" in
          -S|-r|-R|-P|-p|-q)
            extra_opts+=("$opt")
            if [[ "$opt" != "-q" && $# -gt 0 ]]; then
              extra_opts+=("$1")
              shift
            fi
            ;;
          -S*|-r*|-R*|-P*|-p*)
            extra_opts+=("$opt")
            ;;
        esac
      done

      _describe -V -t tailscale-hosts 'tailscale host' ts_hosts -M 'm:{a-zA-Z}={A-Za-z} r:|.=* r:|=*' "''${extra_opts[@]}"
    }

    autoload +X _ssh_hosts 2>/dev/null
    if (( $+functions[_ssh_hosts] && ! $+functions[_orig_ssh_hosts] )); then
      functions[_orig_ssh_hosts]=$functions[_ssh_hosts]
      _ssh_hosts() {
        local ret=1
        _orig_ssh_hosts "$@" && ret=0
        _tailscale_official_ssh_hosts "$@" && ret=0
        return ret
      }
    fi
  '';
}
