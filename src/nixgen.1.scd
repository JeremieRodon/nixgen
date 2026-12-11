nixgen(1)

# NAME

nixgen - keep NixOS generations and git history in sync with one tag per generation

# SYNOPSIS

*nixgen* *test* [*--config-file* _PATH_] [*--no-build-logs*] [*--* _ARGS_...]

*nixgen* *switch*|*boot* [*--config-file* _PATH_] [*--no-build-logs*] [*--replace*] [*--* _ARGS_...]

*nixgen* *yank*|*list*|*sync*|*gc* [*--config-file* _PATH_]

*nixgen* *del* [*--config-file* _PATH_] _GENS_...

*nixgen* *help*|*-h*|*--help*

*nixgen* *--version*

# DESCRIPTION

*nixgen* wraps *nixos-rebuild*(8) for a flake-based NixOS configuration kept in
git. Every system generation built from a commit gets an annotated tag
_<prefix><N>_ pointing at that commit, pushed to the remote, where _<N>_ is the
generation number. With the default prefix, checking out (e.g.)
*gen-laptop-42* gives the exact sources of generation 42 of host *laptop*.

The flake must record the revision of each generation; without it, no
generation can be tagged:

```
system.configurationRevision = self.rev or self.dirtyRev or null;
```

Run *nixgen* as your user: it refuses to run as root and calls *sudo*(8) itself,
so git uses your credentials.

# COMMANDS

*test*
	Run *nixos-rebuild test*. Uncommitted changes are allowed; no generation
	is created. Untracked files are invisible to the flake, *test* included:
	*git add* new files before invoking.

*switch*
	Build *HEAD*, switch to it, then tag the new generation and push the tag.
	Refuses to run with uncommitted changes to tracked files. Fails if the new
	generation does not record *HEAD* as its revision.

*boot*
	Same as *switch*, but only prepare the boot partition without activating.

*yank*
	Roll back to the previous generation and delete the current one, with its
	tag. The next *switch* or *boot* reuses its number, effectivel replacing
	it. The current generation must be the latest one. If it is not the running
	system, only the boot entries are updated.

*del* _GENS_...
	Delete generations and their tags. _GENS_ uses the *nix-env*(1) syntax:
	numbers (*42 43*), the last _N_ to keep (*+5*), an age (*30d*) or *old*.

*list*
	List the generations; see *LIST OUTPUT*.

*sync*
	Fetch the remote, pruning branches and tags; fast-forward local branches
	tracking it (diverged branches are left untouched); reconcile tags.
	Repairs tags after a failed push, or after generations were deleted
	without *nixgen*, e.g. by *nix-collect-garbage -d*.
	*Every* local tag absent from the remote is deleted.

*gc*
	Run *nix-collect-garbage*. Deletes no generation.

*help*
	Print a usage summary.

# OPTIONS

Options are accepted anywhere before *--*. An option invalid for the command,
or unknown, is an error.

*--config-file* _PATH_, *--config-file=*_PATH_
	Read the configuration from _PATH_ instead of _/etc/nixgen/config_; see
	*CONFIGURATION FILE*. Fails if _PATH_ does not exist.

*--no-build-logs*
	*test*, *switch*, *boot*: show the progress bar instead of the full
	build logs (*-L*).

*--replace*
	*switch*, *boot*: delete the current generation first, so the new one
	takes its number. Same constraints as *yank*.

*-h*, *--help*
	Print a usage summary and exit, ignoring every other argument.

*--version*
	Print the version and exit, ignoring every other argument.

*--* _ARGS_...
	*test*, *switch*, *boot*: pass _ARGS_ unparsed to *nixos-rebuild*
	(*test*) or *nix build* (*switch*, *boot*), e.g.
	*nixgen switch -- --option cores 4*. Nothing else is forwarded.

# TAGS

Tags are always derived from the revision each generation records, so *sync*
can rebuild them at any time, on any machine sharing the remote. After every
command that creates or deletes generations:

- each generation with a clean revision present in the repository gets an
  annotated tag holding its date, NixOS version and kernel version;
- generations with a dirty, unknown or missing revision stay untagged;
- tags named exactly _<prefix><digits>_ that belong to no existing generation
  are *deleted, locally and on the remote*.

If the remote is unreachable, the generation is still created; run
*nixgen sync* later to push its tag.

# LIST OUTPUT

```
GEN  DATE                NIXOS                    KERNEL   REVISION      TAG                LABELS
*    2026-12-08 21:14:03 26.11.20261205.1a2b3c4   6.12.61  9f3e2d1c0b4a+ -                  running
42   2026-12-08 20:02:11 26.11.20261205.1a2b3c4   6.12.61  4c5d6e7f8a9b  gen-laptop-42      booted default
41   2026-12-01 09:30:47 26.11.20261128.5e6f7a8   6.12.60  0a1b2c3d4e5f  gen-laptop-41
```

*REVISION* is suffixed with *+* when dirty, in yellow on a terminal unless
*NO\_COLOR* is set. *TAG* is *-* when the local tag does not exist.

*GEN* is *\** when the running system does not match any generation, as after
*nixgen test*.

[[ *Label*
:[ *Meaning*
|  *booted*
:  the generation the machine started from, i.e. the generation that can provably boot
|  *default*
:  the generation the system profile points to, i.e. used by default at the next reboot
|  *running*
:  the currently active system

# CONFIGURATION FILE

One _key_*=*_value_ per line, the value running to the end of the line,
without quoting. Blank lines and lines starting with *#* are ignored; any
other line is an error.

Values expand *$*_NAME_ and *${*_NAME_*}* to the value of the variable _NAME_,
which must be set and non-empty; *$$* is a literal *$*. Any other *$* is an
error. Example: *tag\_prefix=nixos-${HOSTNAME}-*.

*flake*
	Flake directory, inside a git checkout. Default: the directory of
	_/etc/nixos/flake.nix_, symlinks resolved.

*nixos\_configuration*
	Attribute of *nixosConfigurations* to build. Default: *$HOSTNAME*.

*remote*
	Git remote holding the tags. Default: *origin*.

*tag\_prefix*
	Tag prefix, which must not end with a digit. Default: *gen-$HOSTNAME-*.

A key only applies when its corresponding variable is unset in the environment;
see *ENVIRONMENT*. The file is the first of *--config-file*,
*NIXGEN\_CONFIG\_FILE* and _/etc/nixgen/config_ that is given; only the last
one may be missing. The *programs.nixgen* NixOS module writes
_/etc/nixgen/config_.

# ENVIRONMENT

*NIXGEN\_CONFIG\_FILE*
	Configuration file path (*--config-file* takes precedence).

*NIXGEN\_FLAKE*
	Flake directory, inside a git checkout. Overrides the *flake*
	configuration value.

*NIXGEN\_NIXOS\_CONFIGURATION*
	Attribute of *nixosConfigurations* to build. Overrides the
	*nixos\_configuration* configuration value.

*NIXGEN\_REMOTE*
	Git remote holding the tags. Overrides the *remote* configuration value.

*NIXGEN\_TAG\_PREFIX*
	Tag prefix, which must not end with a digit. Overrides the *tag\_prefix*
	configuration value.

*NO\_COLOR*
	Disables colours in *list*.

The environment variables take precedence over the content of the configuration
file.

# FILES

_/etc/nixgen/config_
	Default configuration file, optional; see *CONFIGURATION FILE*.

_/etc/nixos/flake.nix_
	Locates the flake when *NIXGEN\_FLAKE* is unset.

_/nix/var/nix/profiles/system_
	The system profile whose generations are managed.

# EXAMPLES

Iterate on a dirty tree, commit, then create and tag generation 42:

```
nixgen test
git commit -am "Enable foo"
nixgen switch
```

Drop a broken generation 42 and its tag; the next *switch* creates 42 again:

```
nixgen yank
```

# SEE ALSO

*nixos-rebuild*(8), *nix-env*(1), *nix-collect-garbage*(1), *git-tag*(1)
