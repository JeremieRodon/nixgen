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
DEFAULT_CONFIG_FILE=/etc/nixgen/config
CONFIG_FILE=${NIXGEN_CONFIG_FILE:-}

CMD=
ACTION=
ERROR=
REPLACE=0
LOGS=1
GENS=()
FORWARD=()

info() { echo "nixgen: $*" >&2; }
die() {
  info "$*"
  exit 1
}

usage() {
  cat <<EOF
Usage: nixgen <command> [OPTIONS] [-- ARGS]

COMMANDS:
  test         nixos-rebuild test, uncommitted changes allowed
  switch       build HEAD, switch to it, tag and push the generation
  boot         same as switch, activated at next boot
  yank         roll back to the previous generation and delete the current one
  del GENS...  delete generations (nix-env syntax: 42 43, +5, 30d, old)
  list         list generations with their revision, tag and labels
  sync         fetch and prune the remote, fast-forward branches, reconcile tags
  gc           collect garbage
  help         print this help

OPTIONS:
  --config-file PATH  configuration file (default: $DEFAULT_CONFIG_FILE)
  --no-build-logs     test, switch, boot: show the progress bar instead of full build logs (-L)
  --replace           switch, boot: delete the current generation first, so the new one takes its number
  -h, --help          print this help
  --version           print the version
  -- ARGS             test, switch, boot: pass ARGS to nixos-rebuild (test) or nix build (switch, boot)

ENVIRONMENT:
  NIXGEN_CONFIG_FILE          configuration file, overridden by --config-file (default: $DEFAULT_CONFIG_FILE)
  NIXGEN_FLAKE                flake directory, inside a git checkout (default: directory of /etc/nixos/flake.nix, symlinks resolved)
  NIXGEN_NIXOS_CONFIGURATION  nixosConfigurations attribute to build (default: \$HOSTNAME)
  NIXGEN_REMOTE               git remote holding the tags (default: origin)
  NIXGEN_TAG_PREFIX           tag prefix (default: gen-\$HOSTNAME-)

The flake must set system.configurationRevision = self.rev or self.dirtyRev or null.
See nixgen(1) for the configuration file and list format.
EOF
}

# Assigns $1 to the variable named $2, expanding $NAME and ${NAME}; $$ is a literal $.
# $3 locates errors.
expand() {
  local s=$1 out='' name
  # shellcheck disable=SC2016
  local re='^([^$]*)\$(\$|\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))(.*)$'
  while [[ $s =~ $re ]]; do
    out+=${BASH_REMATCH[1]}
    if [ "${BASH_REMATCH[2]}" = '$' ]; then
      out+='$'
    else
      name=${BASH_REMATCH[3]:-${BASH_REMATCH[4]}}
      [ -n "${!name:-}" ] || die "$3: \$$name is unset or empty"
      out+=${!name}
    fi
    s=${BASH_REMATCH[5]}
  done
  [[ $s != *'$'* ]] || die "$3: invalid \$; write \$\$ for a literal \$"
  printf -v "$2" %s "$out$s"
}

# Reads key=value lines into the NIXGEN_* variables not already set in the environment.
load_config() {
  local line key n=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
    [[ $line =~ ^(flake|nixos_configuration|remote|tag_prefix)=(.*)$ ]] ||
      die "$CONFIG_FILE:$n: expected {flake,nixos_configuration,remote,tag_prefix}=<value>"
    key=NIXGEN_${BASH_REMATCH[1]^^}
    [ -n "${!key:-}" ] || expand "${BASH_REMATCH[2]}" "$key" "$CONFIG_FILE:$n"
  done <"$CONFIG_FILE"
}

# Sets REMOTE, NIXOS_CONFIGURATION, TAG_PREFIX and REPO from the environment and configuration file.
resolve_settings() {
  if [ -n "$CONFIG_FILE" ]; then
    [ -e "$CONFIG_FILE" ] || die "configuration file $CONFIG_FILE not found"
    load_config
  elif [ -e "$DEFAULT_CONFIG_FILE" ]; then
    CONFIG_FILE=$DEFAULT_CONFIG_FILE
    load_config
  fi
  REMOTE=${NIXGEN_REMOTE:-origin}
  NIXOS_CONFIGURATION=${NIXGEN_NIXOS_CONFIGURATION:-$HOSTNAME}
  TAG_PREFIX=${NIXGEN_TAG_PREFIX:-gen-$HOSTNAME-}
  git check-ref-format "refs/tags/${TAG_PREFIX}0" || die "invalid tag prefix $TAG_PREFIX"
  # A trailing digit would make is_gen_tag match other prefixes' tags (gen-pc for gen-pc25).
  [[ $TAG_PREFIX != *[0-9] ]] || die "tag prefix $TAG_PREFIX must not end with a digit"
  if [ -n "${NIXGEN_FLAKE:-}" ]; then
    REPO=$(readlink -f "$NIXGEN_FLAKE")
  else
    [ -e /etc/nixos/flake.nix ] || die "/etc/nixos/flake.nix not found; set NIXGEN_FLAKE"
    REPO=$(dirname "$(readlink -f /etc/nixos/flake.nix)")
  fi
  [ -e "$REPO/flake.nix" ] || die "$REPO/flake.nix not found"
}

# Errors are only reported by validate_args, so --help and --version win over them.
parse_args() {
  while [ $# -gt 0 ]; do
    case $1 in
    --config-file)
      if [ $# -ge 2 ]; then
        CONFIG_FILE=$2
        shift
      else
        ERROR=${ERROR:-"--config-file: missing path"}
      fi
      ;;
    --config-file=*) CONFIG_FILE=${1#*=} ;;
    --replace) REPLACE=1 ;;
    --no-build-logs) LOGS=0 ;;
    -h | --help) ACTION=${ACTION:-help} ;;
    --version) ACTION=${ACTION:-version} ;;
    --)
      shift
      FORWARD=("$@")
      break
      ;;
    -*) ERROR=${ERROR:-"unknown option $1; pass options for nix build or nixos-rebuild after --"} ;;
    *)
      if [ -n "$CMD" ]; then
        GENS+=("$1")
      else
        CMD=$1
        [ "$CMD" != help ] || ACTION=${ACTION:-help}
      fi
      ;;
    esac
    shift
  done
}

# Handles --help and --version, then rejects options and arguments the command does not take.
validate_args() {
  case $ACTION in
  help)
    usage
    exit
    ;;
  version)
    echo "nixgen $VERSION"
    exit
    ;;
  esac

  [ -z "$ERROR" ] || die "$ERROR"
  case $CMD in
  test | switch | boot | yank | del | list | sync | gc) ;;
  "")
    usage >&2
    exit 1
    ;;
  *)
    info "unknown command $CMD"
    usage >&2
    exit 1
    ;;
  esac
  case $CMD in
  switch | boot) ;;
  *) [ "$REPLACE" = 0 ] || die "--replace: only for switch and boot" ;;
  esac
  case $CMD in
  test | switch | boot) ;;
  *)
    [ "$LOGS" = 1 ] || die "--no-build-logs: only for test, switch and boot"
    [ ${#FORWARD[@]} -eq 0 ] || die "--: only for test, switch and boot"
    ;;
  esac
  case $CMD in
  del) [ ${#GENS[@]} -gt 0 ] || die "del: no generation given" ;;
  *) [ ${#GENS[@]} -eq 0 ] || die "$CMD: unexpected argument ${GENS[0]}" ;;
  esac
}

g() { git -C "$REPO" "$@"; }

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
    msg["$TAG_PREFIX$n"]="NixOS generation $n of $NIXOS_CONFIGURATION"$'\n\n'"Date: $date"$'\n'"NixOS: $ver"$'\n'"Kernel: $kernel"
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
  local args=("${FORWARD[@]}")
  [ "$LOGS" = 0 ] || args=(-L "${args[@]}")
  nixos-rebuild test --flake "$REPO#$NIXOS_CONFIGURATION" --elevate sudo "${args[@]}"
}

cmd_rebuild() {
  local action=$1 head out n rev untracked
  local args=("${FORWARD[@]}")
  [ "$LOGS" = 0 ] || args=(-L "${args[@]}")

  g diff --quiet HEAD -- || die "uncommitted changes in $REPO; commit them or use 'nixgen test'"
  untracked=$(g ls-files --others --exclude-standard)
  [ -z "$untracked" ] || info "untracked files are excluded from the build:"$'\n'"$untracked"
  head=$(g rev-parse HEAD)

  out=$(nix build --no-link --print-out-paths "${args[@]}" "$REPO#nixosConfigurations.$NIXOS_CONFIGURATION.config.system.build.toplevel")
  [ "$REPLACE" = 0 ] || drop_current_gen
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
  sudo nix-env --profile "$PROFILE" --delete-generations "${GENS[@]}"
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

main() {
  parse_args "$@"
  validate_args
  [ "$EUID" -ne 0 ] || die "run as your user; nixgen calls sudo itself"
  resolve_settings

  case $CMD in
  test) cmd_test ;;
  switch | boot) cmd_rebuild "$CMD" ;;
  yank) cmd_yank ;;
  del) cmd_del ;;
  list) cmd_list ;;
  sync) cmd_sync ;;
  gc) sudo nix-collect-garbage ;;
  esac
}

main "$@"
