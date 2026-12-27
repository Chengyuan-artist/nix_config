{ config, pkgs, lib, ... }:
let
  homeDir = config.home.homeDirectory;
in
{
  options = {
    yq-merge = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            expr = lib.mkOption {
              default = null;
              type = lib.types.nullOr lib.types.anything;
              description = "Value to be transformed by `generator` into the merged fragment.";
            };
            generator = lib.mkOption {
              # Cannot set type to lib.types.functionTo lib.types.lines,
              # or the output will be merged.
              type = lib.types.anything;
              description = "Function converting `expr` into serialized text (e.g. builtins.toJSON).";
            };
            preOnChange = lib.mkOption {
              default = "";
              type = lib.types.lines;
            };
            postOnChange = lib.mkOption {
              default = "";
              type = lib.types.lines;
            };
            yqExtraArgs = lib.mkOption {
              default = "";
              type = lib.types.str;
            };
          };
        }
      );
      default = { };
      description = ''
        Use yq to deep-merge declarative config fragments into mutable user files.
        The attribute key is the target file path relative to `$HOME`.
      '';
    };
  };

  config = {
    home.file = builtins.mapAttrs (old_target: value: rec {
      text = value.generator value.expr;
      target = "${dirOf old_target}/yq-merge.${baseNameOf old_target}";
      onChange = /*bash*/ ''
        ${value.preOnChange}
        target_path=${lib.escapeShellArg "${homeDir}/${old_target}"}
        fragment_path=${lib.escapeShellArg "${homeDir}/${target}"}
        if [[ -e "$target_path" ]]; then
          # Operator `*d` deeply merges objects and arrays.
          # See: https://mikefarah.gitbook.io/yq/operators/multiply-merge
          # Note: string arrays in the target are overwritten by the fragment.
          run ${pkgs.yq-go}/bin/yq ea ${value.yqExtraArgs} -i 'select(fileIndex == 0) *d select(fileIndex == 1)' "$target_path" "$fragment_path"
        else
          run ${pkgs.coreutils}/bin/install -m 0644 "$fragment_path" "$target_path"
        fi
        ${value.postOnChange}
      '';
    }) config.yq-merge;
  };
}
