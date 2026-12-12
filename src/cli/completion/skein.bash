# skein's completion for bash. Load it in ~/.bashrc:
#   eval "$(skein completion bash)"
# It asks `skein __complete` for the candidates, giving it the words typed
# so far on standard input, one a line; ":files" asks for the shell's own.
_skein() {
  local IFS=$'\n'
  local out
  out=$(printf '%s\n' "${COMP_WORDS[@]:1:COMP_CWORD}" | "${COMP_WORDS[0]}" __complete 2> /dev/null)
  if [ "$out" = ":files" ]; then
    compopt -o default 2> /dev/null
    COMPREPLY=()
    return
  fi
  # shellcheck disable=SC2207
  COMPREPLY=($out)
}
complete -F _skein skein
