<div id="top"></div>

<!-- PROJECT SHIELDS -->

[![Contributors][contributors-shield]][contributors-url] [![Forks][forks-shield]][forks-url] [![Stargazers][stars-shield]][stars-url] [![Issues][issues-shield]][issues-url] [![MIT License][license-shield]][license-url]

<!-- PROJECT LOGO -->
<br />
<div align="center">

  <p align="center">
    <a href="https://github.com/JeremieRodon/nixgen">
      <img src="assets/logo.svg" alt="nixgen logo" width="128" height="128">
    </a>
  </p>

  <h3 align="center">nixgen</h3>

  <p align="center">
    Keep NixOS generations and git history in sync with one tag per generation.
    <br />
    <br />
    <a href="https://github.com/JeremieRodon/nixgen/issues">Report Bug</a>
    ·
    <a href="https://github.com/JeremieRodon/nixgen/issues">Request Feature</a>
  </p>
</div>

<!-- TABLE OF CONTENTS -->
<details>
  <summary>Table of Contents</summary>
  <ol>
    <li><a href="#about-the-project">About The Project</a></li>
    <li>
      <a href="#getting-started">Getting Started</a>
      <ul>
        <li><a href="#prerequisites">Prerequisites</a></li>
        <li><a href="#installation">Installation</a></li>
      </ul>
    </li>
    <li><a href="#usage">Usage</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
    <li><a href="#contact">Contact</a></li>
    <li><a href="#acknowledgments">Acknowledgments</a></li>
  </ol>
</details>

<!-- ABOUT THE PROJECT -->

## About The Project

`nixgen` wraps `nixos-rebuild` for a flake-based NixOS configuration kept in git. Every system generation built from a commit gets an annotated tag `gen-<host>-<N>` pointing at that commit, pushed to the remote, where `<host>` is the machine's host name and `<N>` the generation number. On a host named `laptop`, checking out `gen-laptop-42` gives you the exact sources of generation 42.

- Tags are derived from the revision each generation records (`system.configurationRevision`), so `nixgen sync` can rebuild them at any time, on any machine sharing the remote.
- Deleting a generation with `nixgen` deletes its tag, locally and on the remote. Generations deleted otherwise (e.g. `nix-collect-garbage -d`) keep their tag until `nixgen sync`.
- `switch` and `boot` refuse to build uncommitted changes; `test` lets you iterate on a dirty tree without creating a generation.
- `yank` and `--replace` let a failed attempt be discarded so the next generation reuses its number.

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- GETTING STARTED -->

## Getting Started

### Prerequisites

- A NixOS system configured from a flake, in a git checkout with a remote you can push to.
- The flake sets the revision of each generation. Without it, no generation is tagged:
  ```nix
  system.configurationRevision = self.rev or self.dirtyRev or null;
  ```
- A recent `nixos-rebuild` (NixOS 26.11 or unstable): `nixgen` uses `list-generations --json`, `--store-path` and `--elevate`.
- `sudo` rights. Run `nixgen` as your user, never as root: git operations must use your credentials.

### Installation

Add the flake as an input and import its NixOS module:

```nix
{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixgen = {
      url = "github:JeremieRodon/nixgen";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixgen, ... }: {
    # nixgen builds the configuration named after the host name, here `laptop`.
    nixosConfigurations.laptop = nixpkgs.lib.nixosSystem {
      modules = [
        nixgen.nixosModules.default
        {
          system.configurationRevision = self.rev or self.dirtyRev or null;
          programs.nixgen.enable = true;
        }
        ./configuration.nix
      ];
    };
  };
}
```

Module options (all optional):

| Option | Default | Environment variable |
| --- | --- | --- |
| `programs.nixgen.flake` | directory of `/etc/nixos/flake.nix`, symlinks resolved | `NIXGEN_FLAKE` |
| `programs.nixgen.host` | host name at run time | `NIXGEN_HOST` |
| `programs.nixgen.remote` | `origin` | `NIXGEN_REMOTE` |
| `programs.nixgen.tagPrefix` | `gen-<host>-` | `NIXGEN_TAG_PREFIX` |

Environment variables override the module options.

> [!WARNING] Tags named `<prefix><N>` that belong to no existing generation are deleted, locally and on the remote.

The package is also exposed as `packages.<system>.nixgen` and through `overlays.default`, for use without the module.

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- USAGE EXAMPLES -->

## Usage

See `man nixgen`.

| Command | Effect |
| --- | --- |
| `nixgen test [OPTS] [ARGS]` | `nixos-rebuild test`; uncommitted changes allowed, no generation created |
| `nixgen switch [OPTS] [ARGS]` | build `HEAD`, switch to it, tag and push the generation |
| `nixgen boot [OPTS] [ARGS]` | same as `switch`, activated at next boot |
| `nixgen yank` | roll back to the previous generation and delete the current one |
| `nixgen del GENS...` | delete generations (`nix-env` syntax: `42 43`, `+5`, `30d`, `old`) |
| `nixgen list` | list the generations with their revision, tag and labels |
| `nixgen sync` | fetch and prune the remote, fast-forward local branches, reconcile tags |
| `nixgen gc` | collect garbage |

| Option | Applies to | Effect |
| --- | --- | --- |
| `--no-build-logs` | `test`, `switch`, `boot` | show the progress bar instead of the full build logs |
| `--replace` | `switch`, `boot` | delete the current generation first, so the new one takes its number |

Other arguments go to `nixos-rebuild` (`test`) or `nix build` (`switch`, `boot`).

Untracked files are invisible to the flake, `test` included: `git add` new files before building.

A typical cycle on a host named `laptop`:

```sh
nixgen test                # iterate on a dirty tree
git commit -am "Enable foo"
nixgen switch              # generation 42, tagged gen-laptop-42
```

If generation 42 turns out broken, drop it and its tag; the next `switch` creates 42 again:

```sh
nixgen yank                # back to 41, generation 42 and gen-laptop-42 deleted
```

`nixgen list` marks dirty revisions with `+`, in yellow on a terminal:

```
GEN  DATE                NIXOS                    KERNEL   REVISION      TAG                LABELS
*    2026-12-08 21:14:03 26.11.20261205.1a2b3c4   6.12.61  9f3e2d1c0b4a+ -                  running
42   2026-12-08 20:02:11 26.11.20261205.1a2b3c4   6.12.61  4c5d6e7f8a9b  gen-laptop-42      booted default
41   2026-12-01 09:30:47 26.11.20261128.5e6f7a8   6.12.60  0a1b2c3d4e5f  gen-laptop-41
```

| Label     | Meaning                                                  |
| --------- | -------------------------------------------------------- |
| `booted`  | the generation the machine started from                  |
| `default` | the generation the system profile points to, booted next |
| `running` | the active system                                        |

The running system gets its own `*` row when it matches no generation, as after `nixgen test`.

If the remote is unreachable after a build, the generation is still created; run `nixgen sync` later to push its tag.

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- CONTRIBUTING -->

## Contributing

Contributions are welcome. Open an issue to discuss significant changes before submitting a pull request.

1. Fork the Project
2. Enter the dev shell (`direnv allow` or `nix develop`), which installs the pre-commit hook, or run `./scripts/install-hooks.sh`
3. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
4. Format your changes (`nix fmt`)
5. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
6. Push to the Branch (`git push origin feature/AmazingFeature`)
7. Open a Pull Request

The pre-commit hook checks the staged content, and aborts the commit on failure, with:

- `nix fmt -- --ci`: Nix formatting;
- `nix run nixpkgs#shfmt -- -i 2 -d src/`: Bash formatting;
- `nix flake check`: `shellcheck` on the scripts and evaluation of the NixOS module.

Run your uncommitted version from the repository (`git add` new files first):

```sh
nix run .#nixgen -- list
```

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- LICENSE -->

## License

Distributed under the MIT License. See `LICENSE` for more information.

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- CONTACT -->

## Contact

Jérémie RODON ([@JeremieRodon](https://github.com/JeremieRodon)) [![LinkedIn][linkedin-shield]][linkedin-url] — [RustyServerless](https://github.com/RustyServerless) [rustysl.com](https://rustysl.com/)

Project Link: [https://github.com/JeremieRodon/nixgen](https://github.com/JeremieRodon/nixgen)

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- ACKNOWLEDGMENTS -->

## Acknowledgments

- [Best-README-Template](https://github.com/othneildrew/Best-README-Template)
- [Img Shields](https://shields.io)
- [OpenCode](https://opencode.ai)

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- MARKDOWN LINKS & IMAGES -->
<!-- https://www.markdownguide.org/basic-syntax/#reference-style-links -->

[contributors-shield]: https://img.shields.io/github/contributors/JeremieRodon/nixgen.svg?style=for-the-badge
[contributors-url]: https://github.com/JeremieRodon/nixgen/graphs/contributors
[forks-shield]: https://img.shields.io/github/forks/JeremieRodon/nixgen.svg?style=for-the-badge
[forks-url]: https://github.com/JeremieRodon/nixgen/network/members
[stars-shield]: https://img.shields.io/github/stars/JeremieRodon/nixgen.svg?style=for-the-badge
[stars-url]: https://github.com/JeremieRodon/nixgen/stargazers
[issues-shield]: https://img.shields.io/github/issues/JeremieRodon/nixgen.svg?style=for-the-badge
[issues-url]: https://github.com/JeremieRodon/nixgen/issues
[license-shield]: https://img.shields.io/github/license/JeremieRodon/nixgen.svg?style=for-the-badge
[license-url]: https://github.com/JeremieRodon/nixgen/blob/main/LICENSE
[linkedin-shield]: https://img.shields.io/badge/linkedin-0077B5?style=for-the-badge&logo=linkedin&logoColor=white
[linkedin-url]: https://linkedin.com/in/JeremieRodon
