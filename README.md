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

`nixgen` wraps `nixos-rebuild` for a flake-based NixOS configuration kept in git. Every generation gets a git tag pointing at the commit it was built from, pushed to your remote: on a host named `laptop`, checking out `gen-laptop-42` gives you the exact sources of generation 42.

- Only committed changes become generations; `nixgen test` lets you iterate on a dirty tree.
- Deleting a generation with `nixgen` deletes its tag too.
- A broken generation can be discarded so the next one reuses its number.

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- GETTING STARTED -->

## Getting Started

### Prerequisites

- A NixOS system configured from a flake, in a git checkout with a remote you can push to.
- NixOS 26.11 or unstable.
- `sudo` rights. Run `nixgen` as your user, not as root.

### Installation

Try it without installing, on a flake at `/etc/nixos/flake.nix`:

```sh
nix run github:JeremieRodon/nixgen -- list
```

#### NixOS module

In your system flake:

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
          # Without it, no generation is tagged.
          system.configurationRevision = self.rev or self.dirtyRev or null;
          programs.nixgen.enable = true;
        }
        ./configuration.nix
      ];
    };
  };
}
```

The defaults expect the flake at `/etc/nixos/flake.nix` (symlinks followed). Otherwise, or to change anything else:

```nix
programs.nixgen = {
  enable = true;
  flake = "$HOME/nixos-config";      # $VAR expands at run time
  nixosConfiguration = "desktop";    # default: $HOSTNAME
  remote = "upstream";               # default: origin
  tagPrefix = "nixos-$HOSTNAME-";    # default: gen-$HOSTNAME-
};
```

#### Package only

Keep `system.configurationRevision` as above, install the package, and configure through `NIXGEN_*` environment variables or a configuration file (see `man nixgen`):

```nix
# `nixgen` is the flake input, passed through `specialArgs`.
{ pkgs, nixgen, ... }:
{
  environment.systemPackages = [ nixgen.packages.${pkgs.stdenv.hostPlatform.system}.nixgen ];
  environment.sessionVariables.NIXGEN_FLAKE = "/home/alice/nixos-config";
}
```

`nixgen.overlays.default` provides `pkgs.nixgen` instead.

> [!WARNING]
> Tags named `<tag prefix><N>` (default `gen-<host name>-<N>`) that belong to no existing generation are deleted, locally and on the remote.

<p align="right">(<a href="#top">back to top</a>)</p>

<!-- USAGE EXAMPLES -->

## Usage

A typical cycle on a host named `laptop`:

```sh
nixgen test                # try uncommitted changes, no generation created
git commit -am "Enable foo"
nixgen switch              # generation 42, tagged gen-laptop-42
nixgen yank                # if you want to discard 42 and go back to 41, 42 and its tag deleted
```

| Command | Effect |
| --- | --- |
| `nixgen test` | activate the working tree without creating a generation |
| `nixgen switch` | build `HEAD`, switch to it, tag the generation |
| `nixgen boot` | same as `switch`, activated at next boot |
| `nixgen yank` | roll back and delete the current generation |
| `nixgen del GENS...` | delete generations |
| `nixgen list` | list generations with their revision and tag |
| `nixgen sync` | sync with the remote and repair tags, e.g. after an offline build |
| `nixgen gc` | collect garbage |

`git add` new files before building: untracked files are invisible to the flake. Options and details are in `man nixgen`.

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

Run your uncommitted version with `nix run .#nixgen -- list`.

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
