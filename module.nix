{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.nixgen;

  env = lib.filterAttrs (_: v: v != null) {
    NIXGEN_FLAKE = cfg.flake;
    NIXGEN_HOST = cfg.host;
    NIXGEN_REMOTE = cfg.remote;
    NIXGEN_TAG_PREFIX = cfg.tagPrefix;
  };

  # Defaults only: variables set in the caller's environment win.
  wrapped = pkgs.symlinkJoin {
    name = "nixgen-wrapped-${cfg.package.version}";
    paths = [ cfg.package ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/nixgen ${
        lib.concatStringsSep " " (
          lib.mapAttrsToList (n: v: "--set-default ${n} ${lib.escapeShellArg v}") env
        )
      }
    '';
    inherit (cfg.package) meta;
  };
in
{
  options.programs.nixgen = {
    enable = lib.mkEnableOption "nixgen, a NixOS generation manager that tags each generation in git";

    package = lib.mkPackageOption pkgs "nixgen" { };

    flake = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/home/alice/nixos-config";
      description = ''
        Directory of the system flake, inside a git checkout.
        When null, the directory of {file}`/etc/nixos/flake.nix` with symlinks resolved.
      '';
    };

    host = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "desktop";
      description = ''
        Attribute of `nixosConfigurations` to build. When null, the host name at run time.
      '';
    };

    remote = lib.mkOption {
      type = lib.types.str;
      default = "origin";
      description = "Git remote the generation tags are pushed to.";
    };

    tagPrefix = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "nixos-gen-";
      description = ''
        Prefix of the generation tags; the generation number is appended.
        When null, `gen-<host>-`.
        Tags named `<prefix><N>` that belong to no existing generation are deleted, locally and on the remote.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ wrapped ];

    warnings = lib.optional (config.system.configurationRevision == null) ''
      programs.nixgen: system.configurationRevision is null, so generations cannot be tagged.
      In your flake, set: system.configurationRevision = self.rev or self.dirtyRev or null;
    '';
  };
}
