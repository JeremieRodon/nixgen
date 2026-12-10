# AGENTS.md

`nixgen` is one Bash script (`src/nixgen.sh`) plus its Bash completion, packaged by `package.nix` and exposed as a NixOS module (`module.nix`) through `flake.nix`.

## Checks

| Command | Covers |
| --- | --- |
| `nix fmt` | Nix files only (nixfmt) |
| `nix flake check` | shellcheck on both scripts (package `checkPhase`) and evaluation/build of the module in a dummy NixOS system |
| `nix run nixpkgs#shfmt -- -i 2 -d src/` | Bash style of `src/` |

- `.hooks/pre-commit` runs all three (`nix fmt -- --ci`) on the staged content when `*.nix`, `flake.lock` or `src/` changes; it is installed by the dev shell or `scripts/install-hooks.sh`.
- The flake only sees git-tracked files: `git add` new files before `nix flake check`/`nix build`.
- There are no tests. Never run `nixgen switch|boot|yank|del|gc|sync` to try a change: they modify the system profile through `sudo` and push/delete tags on the remote. `nixgen` also refuses to run as root.

## Wiring

- `package.nix` copies only `src/` (`lib.fileset`). A new script must be added to the `shellcheck` line in `checkPhase` and to `installPhase`.
- The man page `src/nixgen.1.scd` is rendered by `scdoc` in `buildPhase`; a syntax error fails the build.
- The package has a single output: `module.nix` wraps it with `symlinkJoin`, which only links `out`, so a split `man` output would not be installed by the module.
- Runtime `PATH` gets only `coreutils gawk git jq` via `wrapProgram`; `nix`, `nixos-rebuild`, `nix-env` and `sudo` come from the host. A new external tool needs adding to that list.
- `module.nix` maps options to `NIXGEN_*` variables with `makeWrapper --set-default`, so the caller's environment overrides module options. A null option means "use the script's default", which lives in `nixgen.sh`.
- `nixosModules.default` sets `programs.nixgen.package` from this flake; `module.nix` alone defaults to `pkgs.nixgen` (needs the overlay).

## Script invariants

- Tags are always rebuilt from `nixos-rebuild list-generations --json` (`configurationRevision`) in `reconcile_tags`; never create or delete tags elsewhere. Every command that creates or deletes generations ends with `reconcile_tags`.
- `is_gen_tag` restricts tag handling to exactly `<prefix><digits>`, so other hosts' tags sharing the prefix (`gen-pc-2-5` vs prefix `gen-pc-`) are never deleted. Preserve this when touching tag logic.
- Generations with dirty or unknown revisions, or revisions absent from the repo, stay untagged.
- `switch`/`boot` build with `nix build` first, then call `nixos-rebuild --store-path ... --no-reexec`, then verify that the new generation records `HEAD`.
- An unreachable remote must not fail a build: tag push failures only print a hint to run `nixgen sync`.

## Keeping things in sync

A new command, option or environment variable must be reflected in all of:

- `usage()` in `src/nixgen.sh` and the `case` dispatch at its bottom;
- `src/nixgen-completion.bash`;
- the man page `src/nixgen.1.scd`;
- the command/option tables in `README.md` (and the module options table for module options);
- `module.nix` options for new `NIXGEN_*` variables;
- `CHANGELOG.md` under `[Unreleased]` (Keep a Changelog format). The version lives in `package.nix`.
