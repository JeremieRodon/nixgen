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
- Runtime `PATH` gets only `coreutils gawk git jq` via `wrapProgram`; `nix`, `nixos-rebuild`, `nix-env` and `sudo` come from the host. A new external tool needs adding to that list.
- `module.nix` installs the package unwrapped and writes its options verbatim to `/etc/nixgen/config` as `key=value` lines (`tag_prefix` sets `NIXGEN_TAG_PREFIX`), which `load_config` in `nixgen.sh` parses (never `source`s) only for variables unset in the environment. `--config-file`, then `NIXGEN_CONFIG_FILE`, replace that path. Each key is preceded by `#` comment lines from `settings` in `module.nix`; a null option is written as a commented-out `#key=` line, meaning "use the script's default", which lives in `nixgen.sh`; module defaults that the script also has (`$HOSTNAME`, `gen-$HOSTNAME-`, `origin`) must stay identical to it. Options are `singleLineStr`: a newline would break the format.
- `expand` resolves `$VAR`, `${VAR}` and `$$` in config file values only (no `eval`), failing on unset or empty variables; environment values are used as-is.
- `nixosModules.default` sets `programs.nixgen.package` from this flake; `module.nix` alone defaults to `pkgs.nixgen` (needs the overlay).

## Script invariants

- All arguments are parsed by the single loop in `parse_args`, then validated per command in `validate_args` before `resolve_settings` reads any config; `cmd_*` functions read the resulting globals and never parse arguments. Options are position-independent, unknown options are errors, and only what follows `--` (`FORWARD`) reaches `nix build`/`nixos-rebuild`.
- Tags are always rebuilt from `nixos-rebuild list-generations --json` (`configurationRevision`) in `reconcile_tags`; never create or delete tags elsewhere. Every command that creates or deletes generations ends with `reconcile_tags`.
- `is_gen_tag` restricts tag handling to exactly `<prefix><digits>`, so other hosts' tags sharing the prefix (`gen-pc-2-5` vs prefix `gen-pc-`) are never deleted. Preserve this when touching tag logic.
- Generations with dirty or unknown revisions, or revisions absent from the repo, stay untagged.
- `switch`/`boot` build with `nix build` first, then call `nixos-rebuild --store-path ... --no-reexec`, then verify that the new generation records `HEAD`.
- An unreachable remote must not fail a build: tag push failures only print a hint to run `nixgen sync`.

## Keeping things in sync

A new command, option or environment variable must be reflected in all of:

- `usage()` in `src/nixgen.sh`, the command list in `validate_args` and the `case` dispatch in `main`;
- `src/nixgen-completion.bash`;
- the man page `src/nixgen.1.scd`;
- the command table in `README.md` (commands only: options, environment variables and configuration details live in the man page);
- `module.nix` options for new `NIXGEN_*` variables;
- `CHANGELOG.md` under `[Unreleased]` (Keep a Changelog format). The version lives in `package.nix`.
