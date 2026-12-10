# shellcheck shell=bash

_nixgen() {
  local cur prev cmd opts w l current
  local candidates=()
  cur=${COMP_WORDS[COMP_CWORD]}
  prev=${COMP_WORDS[COMP_CWORD - 1]}

  if [ "$COMP_CWORD" -eq 1 ]; then
    mapfile -t COMPREPLY < <(compgen -W "test switch boot yank del list sync gc help --version" -- "$cur")
    return
  fi

  cmd=${COMP_WORDS[1]}
  case $cmd in
  test | switch | boot)
    if [ "$prev" = --log-format ]; then
      mapfile -t COMPREPLY < <(compgen -W "raw bar bar-with-logs internal-json" -- "$cur")
      return
    fi
    opts="--no-build-logs --log-format"
    [ "$cmd" = test ] || opts="--replace $opts"
    for w in $opts; do
      [[ " ${COMP_WORDS[*]:2:COMP_CWORD-2} " == *" $w "* ]] || candidates+=("$w")
    done
    ;;
  del)
    current=$(readlink /nix/var/nix/profiles/system)
    for l in /nix/var/nix/profiles/system-*-link; do
      [ -e "$l" ] || continue
      [ "${l##*/}" != "$current" ] || continue
      l=${l#/nix/var/nix/profiles/system-}
      candidates+=("${l%-link}")
    done
    candidates+=(old)
    local filtered=()
    for w in "${candidates[@]}"; do
      [[ " ${COMP_WORDS[*]:2:COMP_CWORD-2} " == *" $w "* ]] || filtered+=("$w")
    done
    candidates=("${filtered[@]}")
    ;;
  *)
    return
    ;;
  esac

  mapfile -t COMPREPLY < <(compgen -W "${candidates[*]}" -- "$cur")
}

complete -F _nixgen nixgen
