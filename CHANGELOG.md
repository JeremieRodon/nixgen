# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-11

### Added

- `nixgen` commands: `test`, `switch`, `boot`, `yank`, `del`, `list`, `sync`, `gc`, and `--version`.
- One annotated `<prefix><N>` tag per generation (prefix `gen-$HOSTNAME-` by default), derived from `system.configurationRevision` and pushed to the remote.
- `--replace` option for `switch` and `boot`, and `--no-build-logs` option for `test`, `switch` and `boot`. Options are accepted anywhere on the command line.
- Arguments after `--` forwarded to `nixos-rebuild` (`test`) or `nix build` (`switch`, `boot`); unknown options are rejected.
- Configuration through `NIXGEN_FLAKE`, `NIXGEN_NIXOS_CONFIGURATION`, `NIXGEN_REMOTE` and `NIXGEN_TAG_PREFIX`, set in the environment or in a `key=value` configuration file: `/etc/nixgen/config`, which the `programs.nixgen` module writes, or the file given by `--config-file` or `NIXGEN_CONFIG_FILE`. Configuration file values expand `$VAR` and `${VAR}`. The module comments each key of the file with its purpose and writes null options as commented-out lines.
- Bash completion and `nixgen(1)` man page.
- Nix flake exposing the package, an overlay, the `programs.nixgen` NixOS module and a `nixfmt` formatter for `nix fmt`.

[Unreleased]: https://github.com/JeremieRodon/nixgen/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/JeremieRodon/nixgen/releases/tag/v0.1.0
