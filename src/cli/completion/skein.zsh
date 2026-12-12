#compdef skein
# skein's completion for zsh. Load it in ~/.zshrc, after compinit:
#   eval "$(skein completion zsh)"
# It asks `skein __complete` for the candidates, giving it the words typed
# so far on standard input, one a line; ":files" asks for the shell's own.
_skein() {
  local -a out
  out=(${(f)"$(printf '%s\n' "${(@)words[2,CURRENT]}" | "${words[1]}" __complete 2> /dev/null)"})
  if [[ "${out[1]}" == ":files" ]]; then
    _files
    return
  fi
  compadd -- "${out[@]}"
}
compdef _skein skein
