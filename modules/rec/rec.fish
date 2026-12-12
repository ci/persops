# Fish side of `rec` (modules/rec.nix).

# A Rex pane or session marked for recording (prefix+a or "Record This Pane…",
# modules/rex/init.lua) starts recording at its next prompt: fish hands the pane
# over to rec, and the pane closes with the recording. Only the pane's own
# shell does this, not a fish nested in it (nvim's :terminal, tmux, `nix shell`):
# the first fish in a pane claims it in REC_PANE_SHELL with its pid, which
# nested ones inherit and don't match. exec keeps the pid, so a pane shell
# replaced by `exec fish` (or by rec's fallback) keeps the claim.
# Prompts only come from a shell at a terminal, so `fish -c ...` never gets
# there; the isatty check covers interactive fish fed through a pipe.
if set -q REX_BLOCK
    if not string match -q -- "$REX_BLOCK/*" "$REC_PANE_SHELL"
        or test "$REC_PANE_SHELL" = "$REX_BLOCK/$fish_pid"
        set -g __rec_pane_shell 1
        set -gx REC_PANE_SHELL "$REX_BLOCK/$fish_pid"
    end
end

# Whether this shell is inside an asciinema recording: ASCIINEMA_REC from
# `asciinema rec` (and `rec`), ASCIINEMA_SESSION from `asciinema session`.
function __rec_recording
    set -q ASCIINEMA_REC; or set -q ASCIINEMA_SESSION
end

# A plain `asciinema rec`/`asciinema session` (not rec, which sets its own
# fish_history) keeps this shell's history in memory only, so neither old
# lines in Ctrl+R nor new ones cross between the recording and everyday use.
if __rec_recording; and not set -q REC_FILE
    set -g fish_history ''
end

# The hosts file as rec-ssh-match finds it (an empty XDG_CONFIG_HOME counts
# as unset).
function __rec_hosts_file
    echo (test -n "$XDG_CONFIG_HOME"; and echo $XDG_CONFIG_HOME; or echo ~/.config)/rec/hosts
end

function __rec_rex_prompt --on-event fish_prompt
    set -q __rec_pane_shell; or return
    __rec_recording; and return
    isatty stdin; and isatty stdout; or return
    # exec with background jobs would warn, then kill them on the next try;
    # wait for a prompt without jobs instead.
    jobs -q; and return
    set -l marks ~/rec/.rex
    set -l pane $marks/(string replace -a : _ -- $REX_BLOCK)
    if not test -r $pane; or test -L $pane
        # Tabs can move between sessions. Only ask Rex when a session is marked.
        set -l sessions $marks/session_*
        set -q sessions[1]; or return
        set -l sid (rex --autostart=false --timeout 1s session inspect "$REX_BLOCK" --json 2>/dev/null | jq -er '.session_id')
        test -n "$sid"; or return
        set -l session $marks/(string replace -a : _ -- $sid)
        test -r $session; or return
        # A pane that comes back here after a failed start (rec ran a plain
        # fish instead) waits for a new session marker; its own marker
        # ("Record This Pane…") always tries again.
        set -l try "$REX_BLOCK $sid "(path mtime -- $session)
        test "$REC_TRIED" = "$try"; and return
        set -gx REC_TRIED $try
    end
    # exec: the recording replaces this shell (same directory and
    # environment); if it can't start, rec runs a plain fish instead.
    exec rec --rex -- (status fish-path)
end

# The recording name for ssh with these arguments (rec-ssh-match), or nothing;
# returns 2 for ssh that matches but runs without a recording (ssh -f), 3 for
# verbose ssh, also unrecorded. The
# history hooks and the ssh wrapper all ask about the same command line, so the
# answer is cached until the command finishes.
function __rec_ssh_name
    set -l key (string join \x1e -- $argv)
    if not set -q __rec_ssh_key; or test "$__rec_ssh_key" != "$key"
        set -g __rec_ssh_key $key
        set -g __rec_ssh_val (rec-ssh-match $argv 2>/dev/null)
        set -g __rec_ssh_rc $status
    end
    test -n "$__rec_ssh_val"; or return 1
    echo $__rec_ssh_val
    return $__rec_ssh_rc
end

# Fish still keeps a line it didn't save for one more recall (up-arrow,
# autosuggestion); drop it once the command is done.
function __rec_ssh_forget --on-event fish_postexec
    set -e __rec_ssh_key __rec_ssh_val __rec_ssh_rc
    if set -q __rec_history_drop
        builtin history delete --exact --case-sensitive -- $__rec_history_drop
        set -e __rec_history_drop
    end
end

# Interactive ssh to a host listed in ~/.config/rec/hosts runs under `rec`;
# everything else goes to the ssh that was there before. Scripts, git and scp
# call ssh directly and are never recorded; `command ssh` skips the wrapper.
function __rec_ssh --description 'ssh, recorded with rec for hosts in ~/.config/rec/hosts'
    # A redirected stderr (ssh -v 2>log) would end up in the recording's
    # terminal instead, so that skips recording, like a pipe on stdin/stdout.
    # Inside any asciinema recording, ssh is already on the record.
    # fish runs a function in the foreground even with &, so `ssh ... &`
    # (a tunnel) goes straight to ssh, unrecorded, to stay a background job.
    if __rec_ssh_backgrounded $argv
        command ssh $argv &
        return
    end
    if not __rec_recording; and isatty stdin; and isatty stdout; and isatty stderr
        set -l name (__rec_ssh_name $argv)
        switch $status
            case 0
                # Ghostty's own ssh wrapper (bypassed here) would install its terminfo.
                if test "$TERM" = xterm-ghostty
                    rec $name -- env TERM=xterm-256color ssh $argv
                else
                    rec $name -- ssh $argv
                end
                return $status
            case 3
                # A ControlPersist master started by verbose ssh (or its
                # ProxyJump) keeps the debug output on the terminal, and a
                # recording would wait for that master to exit.
                echo "rec: ssh -v is not recorded" >&2
        end
    end
    if functions -q __rec_ssh_next
        __rec_ssh_next $argv
    else
        command ssh $argv
    end
end

# Whether the command line runs this ssh as a background job (... ssh ARGS &).
# The function only sees the whole line, so find the job: a background one
# that starts with ssh and these arguments, or the line's only ssh job.
function __rec_ssh_backgrounded
    # string collect keeps a multiline command line whole.
    set -l line (status current-commandline | string collect)
    string match -q -- '*&*' "$line"; or return 1
    # Raw tokens keep quotes, so a quoted '&' stays an argument; the
    # unescaped ones compare with $argv.
    printf '%s' "$line" | read -lz --tokenize-raw --list raw
    printf '%s' "$line" | read -lz --tokenize --list words
    test (count $raw) = (count $words); or return 1
    set -a raw \;
    set -a words \;
    set -l job
    set -l ssh_jobs 0
    set -l bg_args
    for i in (seq (count $raw))
        if string match -qr -- '^(;|&&|\|\||&|\n)$' $raw[$i]
            # `and`/`or`/`not` and VAR=value lead a job without changing
            # its command.
            while set -q job[1]
                and begin
                    contains -- "$job[1]" and or not
                    or string match -qr -- '^[A-Za-z_][A-Za-z0-9_]*=' $job[1]
                end
                set -e job[1]
            end
            if test "$job[1]" = ssh
                set ssh_jobs (math $ssh_jobs + 1)
                if test "$raw[$i]" = "&"
                    test "$job[2..]" = "$argv"; and return 0
                    set bg_args 1
                end
            end
            set job
        else
            set -a job $words[$i]
        end
    end
    test $ssh_jobs = 1; and set -q bg_args[1]
end

# Ghostty's shell integration defines its own ssh on the first prompt, after
# this file runs, so (re)wrap whatever ssh is current before each prompt. With
# no hosts listed, ssh stays as it was (a function can't run in the background).
function __rec_ssh_install --on-event fish_prompt
    set -l details (functions --details --verbose ssh)
    if not test -s (__rec_hosts_file)
        if test "$details[5]" = __rec_ssh_wrapper
            functions -e ssh
            functions -q __rec_ssh_next; and functions -c __rec_ssh_next ssh
            functions -e __rec_ssh_next
        end
        return
    end
    if test "$details[5]" = __rec_ssh_wrapper
        return
    end
    functions -e __rec_ssh_next
    functions -q ssh; and functions -c ssh __rec_ssh_next
    function ssh --wraps ssh --description __rec_ssh_wrapper
        __rec_ssh $argv
    end
end
__rec_ssh_install

# Keep ssh to a recorded host out of everyday history, so its name never comes
# back as an autosuggestion while sharing the screen. A `rec` recording keeps
# its own history (fish_history), which may keep it; a plain `asciinema rec`
# doesn't. Defining this replaces fish's default, so keep skipping
# leading-space commands.
function fish_should_add_to_history
    if not set -q REC_FILE; and __rec_private_line $argv[1]
        # Fish still keeps a line it didn't save for one more recall; drop it
        # once the command is done (__rec_ssh_forget).
        set -g __rec_history_drop $argv[1]
        return 1
    end
    string match -qr '^\s' -- $argv[1]; and return 1
    return 0
end

# Whether WORD runs COMMAND (ssh, rec): the command, a path to it, or a fish
# alias for it (alias s ssh, alias s=ssh).
function __rec_runs -a command word
    string match -qr -- "(^|/)$command\$" $word; and return 0
    functions -q -- $word; or return 1
    set -l details (functions --details --verbose -- $word)
    string match -qr -- "^alias [^ =]+[ =](\\S*/)?$command(\\s|\$)" "$details[5]"
end

# Whether a command line names a recording: `rec NAME`, or ssh to a host in
# ~/.config/rec/hosts, anywhere on the line or in a command substitution.
function __rec_private_line
    # Tokenize as fish does, so ssh 'host' matches like ssh host, and check
    # every ssh on the line (cd x; ssh host, env A=1 ssh host). An ssh that
    # isn't a command (echo ssh host) only costs that line its history.
    printf '%s' $argv[1] | read -lz --tokenize --list words
    # `rec NAME` (or /path/to/rec NAME, or an alias) carries the name itself.
    for word in $words
        __rec_runs rec $word; and return 0
    end
    # A command substitution is one token here (set v (ssh host uname)):
    # check its inside as a line of its own, without running it.
    for word in $words
        string match -qr -- '(?s)\(.*\b(ssh|rec)\b' $word; or continue
        # Each balanced (...) on its own ((date)-(ssh host)), plus everything
        # after the first "(" for an unclosed one; both are shorter than the
        # word, so this ends.
        set -l inner (string match -arg -- '(?s)\(((?:[^()]|(?R))*)\)' $word)
        set -a inner (string replace -r -- '^[^(]*\(' '' $word)
        for part in $inner
            __rec_private_line "$part"; and return 0
        end
    end
    test -s (__rec_hosts_file); or return 1
    set -l i 1
    for word in $words
        set i (math $i + 1)
        # /usr/bin/ssh host skips the wrapper, but not the history filter;
        # an alias for ssh (alias s ssh) goes through it.
        __rec_runs ssh $word; or continue
        # ssh's arguments as the wrapper would get them: up to the end of the
        # command, without redirections (ssh 2>&1 host, ssh > log host; the
        # tokenizer splits 2>&1 into "2>&" and "1").
        set -l args
        set -l skip 0
        for arg in $words[$i..]
            if test $skip = 1
                set skip 0
            else if string match -qr -- '^(;|&&|\|\||\||&|\n)$' $arg
                break
            else if string match -qr -- '^[0-9]*(<|>|>>|>\||<>|&>|&>>|>&|<&)$' $arg
                set skip 1
            else if not string match -qr -- '^[0-9]*(<|>|&>)' $arg
                set -a args $arg
            end
        end
        set -q args[1]; or continue
        # The destination may only exist once fish expands the line
        # (ssh $host, ssh (pick-host)), which can't happen here without
        # running it: keep any such line out of history.
        string match -qr -- '[$({*]' $args; and return 0
        # Also try each argument on its own: a destination after an option
        # parsing gets wrong (an unknown option) still matches.
        set -l found (__rec_ssh_name $args)
        for arg in $args
            test -n "$found"; and break
            set found (rec-ssh-match $arg 2>/dev/null)
        end
        test -n "$found"; and return 0
    end
    return 1
end

# Atuin (home.nix) keeps its own, synced history and owns Ctrl+R. Outside a
# recording it follows the rule above; inside one it records nothing, and
# Ctrl+R goes back to fish's pager over the recording's own history, so other
# names never show up in a recorded (or shared) screen. Atuin's hooks come from
# its own init in config.fish, so this runs at the first prompt, after it.
function __rec_atuin --on-event fish_prompt
    functions -e __rec_atuin
    functions -q _atuin_preexec; or return
    if __rec_recording
        functions -e _atuin_preexec
        for mode in default insert
            bind -M $mode ctrl-r history-pager
        end
        return
    end
    functions -c _atuin_preexec __rec_atuin_preexec
    function _atuin_preexec --on-event fish_preexec
        # The same rule as fish_should_add_to_history, without its side
        # effect: fish gave that the line trimmed, which is what it deletes.
        string match -qr '^\s' -- $argv[1]; and return
        __rec_private_line $argv[1]; and return
        __rec_atuin_preexec $argv
    end
end
