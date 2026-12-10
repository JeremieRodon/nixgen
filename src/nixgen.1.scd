nixgen(1)

# NAME

nixgen - keep NixOS generations and git history in sync with one tag per generation

# SYNOPSIS

*nixgen* *test* [*--no-build-logs*] [_ARGS_...]

*nixgen* *switch*|*boot* [*--no-build-logs*] [*--replace*] [_ARGS_...]

*nixgen* *yank*

*nixgen* *del* _GENS_...

*nixgen* *list*|*sync*|*gc*|*help*

*nixgen* *--version*

# DESCRIPTION

*nixgen* wraps *nixos-rebuild*(8) for a flake-based NixOS configuration kept in
git. Every system generation built from a commit gets an annotated tag
_<prefix><N>_ pointing at that commit, pushed to the remote, where _<N>_ is the
generation number. Checking out *gen-laptop-42* gives the exact sources of
generation 42 of host *laptop*.

The flake must record the revision of each generation; without it, no
generation is tagged:

```
system.configurationRevision = self.rev or self.dirtyRev or null;
```

Run *nixgen* as your user: it refuses to run as root and calls *sudo*(8) itself,
so git uses your credentials.

Untracked files are invisible to the flake, *test* included: *git add* new
files before building.

# COMMANDS

*test* [*--no-build-logs*] [_ARGS_...]
	Run *nixos-rebuild test*. Uncommitted changes are allowed; no generation
	is created.

*switch* [*--no-build-logs*] [*--replace*] [_ARGS_...]
	Build *HEAD*, switch to it, then tag the new generation and push the tag.
	Refuses to run with uncommitted changes to tracked files. Fails if the new
	generation does not record *HEAD* as its revision.

*boot* [*--no-build-logs*] [*--replace*] [_ARGS_...]
	Same as *switch*, activated at next boot.

*yank*
	Roll back to the previous generation and delete the current one, with its
	tag. The next *switch* or *boot* reuses its number. The current generation
	must be the latest one. If it is not the running system, only the boot
	entries are updated.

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
	*Every* local tag absent from the remote is deleted, not only generation
	tags: push local-only tags before running it.

*gc*
	Run *nix-collect-garbage*. Deletes no generation.

*help*, *-h*, *--help*
	Print a usage summary.

*--version*
	Print the version.

# OPTIONS

*--no-build-logs*
	Show the progress bar instead of the full build logs (*-L*).

*--replace*
	*switch*, *boot*: delete the current generation first, so the new one
	takes its number. Same constraints as *yank*.

Other _ARGS_ go to *nixos-rebuild* (*test*) or *nix build* (*switch*, *boot*).

# TAGS

Tags are always derived from the revision each generation records, so *sync*
can rebuild them at any time, on any machine sharing the remote. After every
command that creates or deletes generations:

- each generation with a clean revision present in the repository gets an
  annotated tag holding its date, NixOS version and kernel version;
- generations with a dirty, unknown or missing revision stay untagged;
- tags named exactly _<prefix><digits>_ that belong to no existing generation
  are *deleted, locally and on the remote*. Other tags sharing the prefix, such
  as *gen-pc-2-5* for the prefix *gen-pc-*, are left alone.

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

The running system gets its own *\** row when it matches no generation, as
after *nixgen test*.

[[ *Label*
:[ *Meaning*
|  *booted*
:  the generation the machine started from
|  *default*
:  the generation the system profile points to, booted next
|  *running*
:  the active system

# ENVIRONMENT

*NIXGEN\_FLAKE*
	Flake directory, inside a git checkout. Default: the directory of
	_/etc/nixos/flake.nix_, symlinks resolved.

*NIXGEN\_HOST*
	Attribute of *nixosConfigurations* to build. Default: the host name.

*NIXGEN\_REMOTE*
	Git remote holding the tags. Default: *origin*.

*NIXGEN\_TAG\_PREFIX*
	Tag prefix. Default: *gen-*_<NIXGEN\_HOST>_*-*.

*NO\_COLOR*
	Disables colours in *list*.

When installed through the *programs.nixgen* NixOS module, the module options
only set defaults: these variables still override them.

# FILES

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
