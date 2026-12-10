# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0]

### Added

- `nixgen` commands: `test`, `switch`, `boot`, `yank`, `del`, `list`, `sync`, `gc`, and `--version`.
- One annotated `gen-<host>-<N>` tag per generation, derived from `system.configurationRevision` and pushed to the remote.
- `--replace` option for `switch` and `boot`, and `--no-build-logs` option for `test`, `switch` and `boot`.
- Configuration through `NIXGEN_FLAKE`, `NIXGEN_HOST`, `NIXGEN_REMOTE` and `NIXGEN_TAG_PREFIX`.
- Bash completion and `nixgen(1)` man page.
- Nix flake exposing the package, an overlay, the `programs.nixgen` NixOS module and a `nixfmt` formatter for `nix fmt`.

[Unreleased]: https://github.com/JeremieRodon/nixgen/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/JeremieRodon/nixgen/releases/tag/v0.1.0
