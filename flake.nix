{
  description = "Keep NixOS generations and git history in sync with one tag per generation";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: rec {
        nixgen = pkgs.callPackage ./package.nix { };
        default = nixgen;
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.shellcheck
            pkgs.shfmt
          ];
          shellHook = ''
            echo "Setting up development environment..."
            ./scripts/install-hooks.sh
          '';
        };
      });

      overlays.default = final: _prev: {
        nixgen = final.callPackage ./package.nix { };
      };

      nixosModules.default =
        {
          lib,
          pkgs,
          ...
        }:
        {
          imports = [ ./module.nix ];
          programs.nixgen.package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.nixgen;
        };
      nixosModules.nixgen = self.nixosModules.default;

      checks = forAllSystems (pkgs: {
        nixgen = self.packages.${pkgs.stdenv.hostPlatform.system}.nixgen;
        module =
          (nixpkgs.lib.nixosSystem {
            modules = [
              self.nixosModules.default
              {
                nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
                boot.loader.grub.enable = false;
                fileSystems."/" = {
                  device = "none";
                  fsType = "tmpfs";
                };
                system.stateVersion = "26.05";
                system.configurationRevision = "0000000000000000000000000000000000000000";
                programs.nixgen = {
                  enable = true;
                  flake = "/srv/nixos-config";
                  tagPrefix = "test-";
                };
              }
            ];
          }).config.system.path;
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
