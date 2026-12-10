#!/usr/bin/env bash
set -euo pipefail

# Manages NixOS system generations and keeps one "<prefix><N>" tag per
# generation on the remote. Each generation records the commit it was built from
# (system.configurationRevision in the flake); tags are derived from that record,
# so `nixgen sync` can always rebuild them.
#
# Deleting the latest generation lets the next one reuse its number: Nix numbers
# a new generation as the highest existing one + 1.

VERSION=0.1.0
PROFILE=/nix/var/nix/profiles/system
REMOTE=${NIXGEN_REMOTE:-origin}
HOST=${NIXGEN_HOST:-$(uname -n)}
TAG_PREFIX=${NIXGEN_TAG_PREFIX:-gen-$HOST-}

info() { echo "nixgen: $*" >&2; }
die() {
  info "$*"
  exit 1
}

if [ "${1:-}" = --version ]; then
  echo "nixgen $VERSION"
  exit
fi

[ "$EUID" -ne 0 ] || die "run as your user; nixgen calls sudo itself"
if [ -n "${NIXGEN_FLAKE:-}" ]; then
  REPO=$(readlink -f "$NIXGEN_FLAKE")
else
  [ -e /etc/nixos/flake.nix ] || die "/etc/nixos/flake.nix not found; set NIXGEN_FLAKE"
  REPO=$(dirname "$(readlink -f /etc/nixos/flake.nix)")
fi
[ -e "$REPO/flake.nix" ] || die "$REPO/flake.nix not found"

g() { git -C "$REPO" "$@"; }

usage() {
  cat <<EOF
Usage: nixgen <command> [args]

  test [OPTS] [ARGS]         nixos-rebuild test, uncommitted changes allowed
  switch [OPTS] [ARGS]       build HEAD, switch to it, tag and push the generation
  boot [OPTS] [ARGS]         same as switch, activated at next boot
  yank                       roll back to the previous generation and delete the current one
  del GENS...                delete generations (nix-env syntax: 42 43, +5, 30d, old)
  list                       list generations with their revision, tag and labels
  sync                       fetch and prune the remote, fast-forward branches, reconcile tags
  gc                         collect garbage
  --version                  print the version

OPTS:
  --no-build-logs  show the progress bar instead of full build logs (-L)
  --replace        switch, boot: delete the current generation first, so the new one takes its number
ARGS go to nixos-rebuild (test) or nix build (switch, boot).

ENVIRONMENT:
  NIXGEN_FLAKE       flake directory, inside a git checkout (default: directory of /etc/nixos/flake.nix, symlinks resolved)
  NIXGEN_HOST        nixosConfigurations attribute (default: host name)
  NIXGEN_REMOTE      git remote holding the tags (default: origin)
  NIXGEN_TAG_PREFIX  tag prefix (default: gen-<NIXGEN_HOST>-)

The flake must set system.configurationRevision = self.rev or self.dirtyRev or null.
EOF
}

# generation, revision, date, nixos version, kernel version, current
gens_tsv() {
  nixos-rebuild list-generations --json |
    jq -r '.[] | [.generation, .configurationRevision, .date, .nixosVersion, .kernelVersion, .current] | @tsv'
}

gen_numbers() {
  local l
  for l in "$PROFILE"-*-link; do
    l=${l#"$PROFILE"-}
    echo "${l%-link}"
  done | sort -n
}

current_gen() {
  local l
  l=$(readlink "$PROFILE")
  l=${l#system-}
  echo "${l%-link}"
}

latest_gen() { gen_numbers | tail -n1; }

previous_gen() { gen_numbers | awk -v c="$1" '$1 < c' | tail -n1; }

gen_revision() {
  "$PROFILE-$1-link/sw/bin/nixos-version" --configuration-revision 2>/dev/null || true
}

refresh_boot_entries() {
  sudo "$PROFILE/bin/switch-to-configuration" boot
}

# Points the profile at the previous generation, without activating it, and
# deletes the current one (nix-env refuses to delete the profile's current generation).
drop_current_gen() {
  local cur prev
  cur=$(current_gen)
  [ "$cur" = "$(latest_gen)" ] || die "current generation $cur is not the latest"
  prev=$(previous_gen "$cur")
  [ -n "$prev" ] || die "generation $cur has no predecessor"
  sudo nix-env --profile "$PROFILE" --switch-generation "$prev"
  sudo nix-env --profile "$PROFILE" --delete-generations "$cur"
}

# True for "<prefix><N>" only, so another host's tags (gen-pc-2-5 for prefix gen-pc-) are left alone.
is_gen_tag() { [[ $1 == "$TAG_PREFIX"* && ${1#"$TAG_PREFIX"} =~ ^[0-9]+$ ]]; }

# Makes the local and remote <prefix><N> tags match the existing generations.
reconcile_tags() {
  local -A want=() msg=() remote=()
  local n rev date ver kernel current t sha ref out
  local untagged=()
  while IFS=$'\t' read -r n rev date ver kernel current; do
    if [ "$rev" = Unknown ] || [[ $rev == *-dirty ]] || ! g cat-file -e "$rev^{commit}" 2>/dev/null; then
      untagged+=("$n")
      continue
    fi
    want["$TAG_PREFIX$n"]=$rev
    msg["$TAG_PREFIX$n"]="NixOS generation $n of $HOST"$'\n\n'"Date: $date"$'\n'"NixOS: $ver"$'\n'"Kernel: $kernel"
  done < <(gens_tsv)
  [ ${#untagged[@]} -eq 0 ] ||
    info "untagged generations (no clean revision recorded): ${untagged[*]}"

  for t in "${!want[@]}"; do
    if [ "$(g rev-parse -q --verify "refs/tags/$t^{commit}" || true)" != "${want[$t]}" ]; then
      g tag -f -a "$t" "${want[$t]}" -m "${msg[$t]}" >/dev/null
    fi
  done
  while read -r t; do
    is_gen_tag "$t" || continue
    [ -n "${want[$t]+x}" ] || g tag -d "$t" >/dev/null
  done < <(g tag -l "$TAG_PREFIX*")

  if ! out=$(g ls-remote --tags "$REMOTE" "refs/tags/$TAG_PREFIX*"); then
    info "cannot reach $REMOTE; run 'nixgen sync' later"
    return
  fi
  while read -r sha ref; do
    [ -n "$ref" ] || continue
    t=${ref#refs/tags/}
    is_gen_tag "${t%'^{}'}" || continue
    if [[ $t == *'^{}' ]]; then
      remote["${t%'^{}'}"]=$sha
    elif [ -z "${remote[$t]+x}" ]; then
      remote["$t"]=$sha
    fi
  done <<<"$out"

  local refspecs=()
  for t in "${!want[@]}"; do
    [ "${remote[$t]:-}" = "${want[$t]}" ] || refspecs+=("+refs/tags/$t:refs/tags/$t")
  done
  for t in "${!remote[@]}"; do
    [ -n "${want[$t]+x}" ] || refspecs+=(":refs/tags/$t")
  done
  if [ ${#refspecs[@]} -gt 0 ]; then
    g push --quiet "$REMOTE" "${refspecs[@]}" || info "tag push failed; run 'nixgen sync' later"
  fi
}

fast_forward_branches() {
  local branch upstream cur
  cur=$(g symbolic-ref -q --short HEAD || true)
  while read -r branch upstream; do
    [[ $upstream == "$REMOTE"/* ]] || continue
    if ! g show-ref -q --verify "refs/remotes/$upstream"; then
      info "$branch: upstream $upstream no longer exists"
    elif g merge-base --is-ancestor "refs/remotes/$upstream" "refs/heads/$branch"; then
      continue
    elif ! g merge-base --is-ancestor "refs/heads/$branch" "refs/remotes/$upstream"; then
      info "$branch: diverged from $upstream, left untouched"
    elif [ "$branch" = "$cur" ]; then
      if g merge --ff-only --quiet "refs/remotes/$upstream"; then
        info "$branch: fast-forwarded"
      else
        info "$branch: fast-forward failed"
      fi
    elif g fetch --quiet . "refs/remotes/$upstream:refs/heads/$branch"; then
      info "$branch: fast-forwarded"
    else
      info "$branch: fast-forward failed (checked out in another worktree?)"
    fi
  done < <(g for-each-ref --format='%(refname:short) %(upstream:short)' refs/heads)
}

cmd_test() {
  local a logs=1 args=()
  for a in "$@"; do
    if [ "$a" = --no-build-logs ]; then logs=0; else args+=("$a"); fi
  done
  [ "$logs" = 0 ] || args=(-L "${args[@]}")
  nixos-rebuild test --flake "$REPO#$HOST" --elevate sudo "${args[@]}"
}

cmd_rebuild() {
  local action=$1 replace=0 logs=1 a head out n rev untracked
  local args=()
  shift
  for a in "$@"; do
    case $a in
    --replace) replace=1 ;;
    --no-build-logs) logs=0 ;;
    *) args+=("$a") ;;
    esac
  done
  [ "$logs" = 0 ] || args=(-L "${args[@]}")

  g diff --quiet HEAD -- || die "uncommitted changes in $REPO; commit them or use 'nixgen test'"
  untracked=$(g ls-files --others --exclude-standard)
  [ -z "$untracked" ] || info "untracked files are excluded from the build:"$'\n'"$untracked"
  head=$(g rev-parse HEAD)

  out=$(nix build --no-link --print-out-paths "${args[@]}" "$REPO#nixosConfigurations.$HOST.config.system.build.toplevel")
  [ "$replace" = 0 ] || drop_current_gen
  nixos-rebuild "$action" --store-path "$out" --no-reexec --elevate sudo

  n=$(current_gen)
  rev=$(gen_revision "$n")
  [ "$rev" = "$head" ] || die "generation $n records revision '$rev' instead of $head"
  info "generation $n built from $(g rev-parse --short HEAD)"
  reconcile_tags
}

cmd_yank() {
  local running cur_path
  running=$(readlink -f /run/current-system)
  cur_path=$(readlink -f "$PROFILE")
  drop_current_gen
  if [ "$running" = "$cur_path" ]; then
    nixos-rebuild switch --store-path "$(readlink -f "$PROFILE")" --no-reexec --elevate sudo
  else
    refresh_boot_entries
  fi
  info "current generation: $(current_gen)"
  reconcile_tags
}

cmd_del() {
  [ $# -gt 0 ] || die "del: no generation given"
  sudo nix-env --profile "$PROFILE" --delete-generations "$@"
  refresh_boot_entries
  reconcile_tags
}

# Prints a 13-wide revision cell: short hash, "+" if dirty, coloured if $2 is 1.
# Padding is added outside the escape codes so printf widths stay aligned.
rev_cell() {
  local rev=$1 color=$2 text pad dirty=0
  if [[ $rev == *-dirty ]]; then
    text="${rev:0:12}+"
    dirty=1
  else
    text=${rev:0:12}
  fi
  printf -v pad '%*s' $((13 - ${#text})) ''
  if [ "$dirty" = 1 ] && [ "$color" = 1 ]; then
    printf '\e[33m%s\e[0m%s' "$text" "$pad"
  else
    printf '%s%s' "$text" "$pad"
  fi
}

cmd_list() {
  local running booted n rev date ver kernel current tag path r kdir color=0 matched=0
  local fmt='%-4s %-19s %-24s %-8s %s %-18s %s\n'
  local rows=() labels=()
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then color=1; fi
  running=$(readlink -f /run/current-system)
  booted=$(readlink -f /run/booted-system)
  mapfile -t rows < <(gens_tsv)

  for r in "${rows[@]}"; do
    n=${r%%$'\t'*}
    if [ "$(readlink -f "$PROFILE-$n-link")" = "$running" ]; then matched=1; fi
  done

  printf '%-4s %-19s %-24s %-8s %-13s %-18s %s\n' GEN DATE NIXOS KERNEL REVISION TAG LABELS

  # The running system matches no generation (e.g. after `nixgen test`): show it on its own row.
  if [ "$matched" = 0 ]; then
    date=$(date -d "@$(stat -c %Y /run/current-system)" '+%Y-%m-%d %H:%M:%S')
    ver=$(cat /run/current-system/nixos-version 2>/dev/null || echo -)
    kernel=-
    for kdir in /run/current-system/kernel-modules/lib/modules/*; do
      if [ -d "$kdir" ]; then kernel=${kdir##*/}; fi
    done
    rev=$(/run/current-system/sw/bin/nixos-version --configuration-revision 2>/dev/null || true)
    [ -n "$rev" ] || rev=Unknown
    # shellcheck disable=SC2059
    printf "$fmt" '*' "$date" "$ver" "$kernel" "$(rev_cell "$rev" "$color")" - running
  fi

  for r in "${rows[@]}"; do
    IFS=$'\t' read -r n rev date ver kernel current <<<"$r"
    path=$(readlink -f "$PROFILE-$n-link")
    labels=()
    if [ "$path" = "$booted" ]; then labels+=(booted); fi
    if [ "$current" = true ]; then labels+=(default); fi
    if [ "$path" = "$running" ]; then labels+=(running); fi
    tag=-
    if g rev-parse -q --verify "refs/tags/$TAG_PREFIX$n" >/dev/null; then tag=$TAG_PREFIX$n; fi
    # shellcheck disable=SC2059
    printf "$fmt" "$n" "$date" "$ver" "$kernel" "$(rev_cell "$rev" "$color")" "$tag" "${labels[*]}"
  done
}

cmd_sync() {
  g fetch --quiet --prune --prune-tags "$REMOTE"
  fast_forward_branches
  reconcile_tags
}

case "${1:-}" in
test)
  shift
  cmd_test "$@"
  ;;
switch | boot) cmd_rebuild "$@" ;;
yank) cmd_yank ;;
del)
  shift
  cmd_del "$@"
  ;;
list) cmd_list ;;
sync) cmd_sync ;;
gc) sudo nix-collect-garbage ;;
"" | -h | --help | help) usage ;;
*)
  usage >&2
  exit 1
  ;;
esac
