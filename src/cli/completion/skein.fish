# skein's completion for fish. Load it in ~/.config/fish/config.fish:
#   skein completion fish | source
# It asks `skein __complete` for the candidates, giving it the words typed
# so far on standard input, one a line; ":files" asks for the shell's own.
function __skein_complete
    set -l tokens (commandline -opc)
    set -l program $tokens[1]
    set -e tokens[1]
    set -l out (printf '%s\n' $tokens (commandline -ct) | $program __complete 2>/dev/null)
    if test "$out[1]" = ":files"
        __fish_complete_path (commandline -ct)
        return
    end
    printf '%s\n' $out
end
complete -c skein -f -a '(__skein_complete)'
