# shellcheck shell=bash

_nixgen() {
  local cur prev cmd='' w l current i
  local used=() candidates=() filtered=()
  cur=${COMP_WORDS[COMP_CWORD]}
  prev=${COMP_WORDS[COMP_CWORD - 1]}

  for ((i = 1; i < COMP_CWORD; i++)); do
    w=${COMP_WORDS[i]}
    case $w in
    --) return ;;
    --config-file)
      used+=(--config-file)
      # Bash splits --config-file=PATH into "--config-file" "=" "PATH".
      [ "${COMP_WORDS[i + 1]}" != = ] || i=$((i + 1))
      i=$((i + 1))
      ;;
    --config-file=*) used+=(--config-file) ;;
    -*) used+=("$w") ;;
    *)
      if [ -z "$cmd" ]; then cmd=$w; else used+=("$w"); fi
      ;;
    esac
  done

  if [ "$prev" = --config-file ] || { [ "$prev" = = ] && [ "${COMP_WORDS[COMP_CWORD - 2]}" = --config-file ]; }; then
    [ "$cur" != = ] || return
    compopt -o filenames
    mapfile -t COMPREPLY < <(compgen -f -- "$cur")
    return
  fi

  candidates=(--config-file)
  case $cmd in
  '') candidates+=(test switch boot yank del list sync gc help --help --version) ;;
  test) candidates+=(--no-build-logs --) ;;
  switch | boot) candidates+=(--replace --no-build-logs --) ;;
  yank | list | sync | gc) ;;
  del)
    current=$(readlink /nix/var/nix/profiles/system)
    for l in /nix/var/nix/profiles/system-*-link; do
      [ -e "$l" ] || continue
      [ "${l##*/}" != "$current" ] || continue
      l=${l#/nix/var/nix/profiles/system-}
      candidates+=("${l%-link}")
    done
    candidates+=(old)
    ;;
  *) return ;;
  esac

  for w in "${candidates[@]}"; do
    [[ " ${used[*]} " == *" $w "* ]] || filtered+=("$w")
  done
  mapfile -t COMPREPLY < <(compgen -W "${filtered[*]}" -- "$cur")
}

complete -F _nixgen nixgen
