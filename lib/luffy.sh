# Ask Luffy from the command line without leaving the prompt (sourced by zshrc).
#
#   Alt-Enter   ask Luffy what you typed instead of running it as a command.
#               Your question stays on the prompt line but is never executed:
#               the ask runs just before the next prompt. The question is the first line of the
#               answer, and `lask '<question>'` goes into history (Up + Enter
#               re-asks). A spinner shows the question until Luffy answers, then
#               the answer is printed. While it waits:
#                 - Enter   -> send it to the background: you get your prompt
#                              back and a notice appears when the answer is ready
#                 - Ctrl-C  -> cancel the request
#               Keys typed meanwhile are kept for the next prompt.
#               On an empty line right after a failed command, Alt-Enter asks
#               Luffy why it failed and how to fix it.
#               Start the line with "/think " to make Luffy reason before it
#               answers: slower, for hard questions (also `lask --think ...`).
#   Alt-a       view the latest answer (tmux/Rex popup, or a pager elsewhere).
#
# Luffy remembers the conversation per terminal session (the tmux session name or
# Rex session label, or the tty elsewhere), so a follow-up question works: Alt-Enter again.
#   lreset   clear this session's conversation and this pane's terminal snapshot.
#            The conversation also expires after 2 hours idle.
#
# Luffy is aware of the terminal: before every prompt a small state file records
# the directory, the last command with its exit status and duration, and the tmux
# pane it ran in (see _luffy_write_context), so "why did that fail?" needs no
# copy-paste. A failed command also gets a faint one-line hint, and a command
# that is not found gets a typo fix or install hint, or, if it is clearly a
# question ("how do I undo a commit"), is simply asked to Luffy.
#   LUFFY_HINT=0          no hint after a failed command
#   LUFFY_SUGGEST=0       no suggestion after "command not found"
#   LUFFY_NOT_FOUND_ASK=0 do not ask Luffy when a "command" is really a question
#   LUFFY_WARMUP=fast|all|off   which model to preload when a shell starts
#                         (default fast; it does nothing unless models.fast is set)
#
#   lask <question>   same as Alt-Enter, from a script or by hand
#   lreset            clear this session's conversation and terminal snapshot
#   lview [file]      view an answer (default: the latest)
#   luffy-answers     fzf picker over saved answers: --all for every session, --search WORDS to search them
#
# Answers are saved as Markdown in ~/.local/share/luffy/answers/<session>/ (per terminal
# session, like the conversation), so Alt-a only shows this session's answers. A file only
# appears there once the answer is complete.
#
# Everything is a normal command on purpose: drawing from inside the line
# editor breaks with multi-line prompts (starship), which wipe the output.
#
# While typing, a line that looks like a question (starts with what/why/how/...
# or is 4+ words and not a command) is tinted instead of shown as an error, so
# you can tell it is meant for Luffy. See _zsh_highlight_highlighter_luffy_paint.

# Installed by lib/install-luffy.sh into ~/.local/bin; override with LUFFY_BIN.
typeset -g LUFFY_BIN="${LUFFY_BIN:-${commands[luffy]:-$HOME/.local/bin/luffy}}"
typeset -g LUFFY_ANSWERS_DIR="${LUFFY_ANSWERS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/luffy/answers}"
typeset -gi _LUFFY_SEQ=0
typeset -gA _LUFFY_JOBS   # fd -> "seq<TAB>question"
typeset -gi _LUFFY_UNSEEN=0   # background answers that finished but were not viewed yet

# Prompt indicator. starship's [env_var.LUFFY_STATE] module (see
# config/starship/starship.toml) shows this variable, and shows nothing when it
# is unset, so it only ever appears where this file is loaded, i.e. where luffy
# is installed. "luffy ⏳" while a background ask runs, "luffy ✔" when an answer
# is waiting for Alt-a.
_luffy_update_state() {
    if (( ${#_LUFFY_JOBS} )); then
        export LUFFY_STATE='luffy ⏳'
    elif (( _LUFFY_UNSEEN )); then
        export LUFFY_STATE='luffy ✔'
    else
        unset LUFFY_STATE
    fi
}

zmodload zsh/zselect 2>/dev/null
zmodload zsh/system 2>/dev/null      # $sysparams[pid]
zmodload zsh/datetime 2>/dev/null    # strftime, $EPOCHSECONDS

# ---------------------------------------------------------------------------
# viewing

_luffy_latest() {
    local -a files
    files=( "$LUFFY_ANSWERS_DIR/${LUFFY_SESSION:-default}"/*.md(N.om[1]) )
    REPLY=${files[1]}
    [[ -n $REPLY ]]
}

# Open "$1" (a shell command) in a floating Rex layer; closes when it exits.
# Fails (non-zero) outside Rex or if the server refuses, so callers can fall back.
_luffy_rex_popup() {
    [[ -n ${REX_BLOCK:-} ]] && (( $+commands[rex] )) || return 1
    local sid cmd=$1
    sid=$(command rex session inspect --json 2>/dev/null \
        | sed -n 's/^ *"session_id": *"\([^"]*\)".*/\1/p' | head -1)
    [[ -n $sid ]] || return 1
    cmd=${cmd//\\/\\\\}; cmd=${cmd//\"/\\\"}
    command rex api call -s "$sid" session.new_layer '{"bounds":[0.05,0.075,0.9,0.85],"focus":true,"layout":{"block":{"flavor":"com.superlogical.terminal.shell","options":{"command":["zsh","-lc","'"$cmd"'"],"shell":"none"}}}}' \
        >/dev/null 2>&1
}

# Render a saved answer in a tmux/Rex popup, or a pager elsewhere.
_luffy_show() {
    local file=$1
    _LUFFY_UNSEEN=0
    _luffy_update_state
    if [[ -n ${TMUX:-} ]]; then
        command tmux display-popup -E -w 90% -h 85% -b rounded -T ' luffy answer (q: close) ' \
            "${(q)LUFFY_BIN} --render ${(q)file} | less -R"
    elif _luffy_rex_popup "${(q)LUFFY_BIN} --render ${(q)file} | less -R"; then
        :
    else
        "$LUFFY_BIN" --render "$file" | less -RFX
    fi
}

lview() {
    local file=$1
    if [[ -z $file ]]; then
        _luffy_latest && file=$REPLY || { print -u2 'luffy: no saved answers yet (Alt-Enter asks one)'; return 1 }
    fi
    _luffy_show "$file"
}

# Browse saved answers in fzf (preview on the right, Enter opens one).
#   luffy-answers                 this session's answers
#   luffy-answers --all           every session (and answers saved before sessions existed)
#   luffy-answers --search WORDS  only answers whose question or text contains every word
#   luffy-answers -a -s raft      both
luffy-answers() {
    emulate -L zsh
    setopt local_options extended_glob null_glob

    local all=0 query=""
    while (( $# )); do
        case $1 in
            -a|--all) all=1 ;;
            -s|--search)
                shift
                (( $# )) || { print -u2 'luffy-answers: --search needs some text'; return 2 }
                query=$1 ;;
            -h|--help)
                print 'usage: luffy-answers [--all] [--search WORDS]'
                print '  --all, -a      every session, not just this one'
                print '  --search, -s   only answers containing every word (question or text, any case)'
                return 0 ;;
            *) print -u2 "luffy-answers: unknown option $1 (try --help)"; return 2 ;;
        esac
        shift
    done
    (( $+commands[fzf] )) || { print -u2 'luffy-answers needs fzf'; return 127 }

    local -a files
    if (( all )); then
        files=( "$LUFFY_ANSWERS_DIR"/*.md(N.) "$LUFFY_ANSWERS_DIR"/*/*.md(N.) )
    else
        files=( "$LUFFY_ANSWERS_DIR/${LUFFY_SESSION:-default}"/*.md(N.) )
    fi
    (( $#files )) || { print -u2 'no saved answers yet'; return 1 }

    # Every search word must appear somewhere in the file (fixed text, any case).
    local word
    if [[ -n $query ]]; then
        for word in ${=query}; do
            files=( ${(M)${(f)"$(command grep -liF -e "$word" -- $files 2>/dev/null)"}:#?*} )
            (( $#files )) || break
        done
        (( $#files )) || { print -u2 "luffy-answers: no answers match '$query'"; return 1 }
    fi

    # One row per answer: sortkey <TAB> path <TAB> what fzf shows. Newest first.
    local f b sess when q snip tag first=${${=query}[1]} d=$'\e[2m' r=$'\e[0m'
    local -a rows
    for f in $files; do
        b=${f:t}
        if [[ ${f:h} == ${LUFFY_ANSWERS_DIR%/} ]]; then sess='-'; else sess=${${f:h}:t}; fi
        when="${b[5,6]}-${b[7,8]} ${b[10,11]}:${b[12,13]}"
        q=$(head -1 "$f" 2>/dev/null); q=${q#> }
        snip=""
        if [[ -n $first ]]; then
            snip=$(tail -n +3 "$f" 2>/dev/null | command grep -iF -m1 -e "$first" | tr -d '*`#' | cut -c1-80)
        fi
        tag=""; (( all )) && tag="${d}[${sess}]${r}  "
        rows+=( "${b}"$'\t'"${f}"$'\t'"${d}${when}${r}  ${tag}${q}${snip:+  ${d}· ${snip}${r}}" )
    done

    local scope header pick
    (( all )) && scope='all sessions' || scope="session ${LUFFY_SESSION:-default} (--all for every session)"
    local noun="answers"; (( ${#rows} == 1 )) && noun="answer"
    header="${#rows} ${noun} · ${scope}${query:+ · matching '$query'}"
    pick=$(
        print -rl -- $rows | sort -r | fzf --ansi --delimiter=$'\t' --with-nth=3 \
            --prompt='answers > ' --header="$header" \
            --preview="${(q)LUFFY_BIN} --render {2}" --preview-window=right,60%,wrap
    ) || return 0
    [[ -n $pick ]] && _luffy_show "${${(ps:\t:)pick}[2]}"
}

# ---------------------------------------------------------------------------
# asking

# Clear this terminal's context: the session's conversation and this pane's
# terminal snapshot (saved answers are kept). `luffy --context` shows what is held.
lreset() {
    [[ -x $LUFFY_BIN ]] || { print -u2 "luffy: $LUFFY_BIN not found"; return 127 }
    "$LUFFY_BIN" --clear --session "${LUFFY_SESSION:-default}"
}

# Cancel a running ask: tell the worker to discard its result, stop luffy, and
# close our end of the pipe. $1 = answer file path (without extension handling),
# $2 = the worker's pipe fd.
_luffy_cancel() {
    local file=$1 fd=$2 pid="" n
    : > "$file.cancel"
    # The worker records luffy's pid right after starting it.
    for n in 1 2 3 4 5 6 7 8 9 10; do
        [[ -s $file.pid ]] && { pid=$(<"$file.pid"); break }
        sleep 0.1
    done
    [[ -n $pid ]] && command kill "$pid" 2>/dev/null
    exec {fd}<&-
}

lask() {
    emulate -L zsh
    setopt local_traps extended_glob

    # Thinking mode (slower, reasons before answering): `lask --think ...` or a
    # leading "/think " in the question (so it works from Alt-Enter and Enter).
    local think=0
    while [[ $1 == --think ]]; do think=1; shift; done
    local question="$*"
    question=${question##[[:space:]]#}
    question=${question%%[[:space:]]#}
    if [[ $question == /think || $question == /think[[:space:]]* ]]; then
        think=1
        question=${question#/think}
        question=${question##[[:space:]]#}
    fi
    if [[ -z $question ]]; then
        print -u2 'usage: lask [--think] <question>'
        return 2
    fi
    if [[ ! -x $LUFFY_BIN ]]; then
        print -u2 "luffy: $LUFFY_BIN not found"
        return 127
    fi

    local oneline=${question//$'\n'/ }
    local seq=$(( ++_LUFFY_SEQ ))
    local dir="$LUFFY_ANSWERS_DIR/${LUFFY_SESSION:-default}"    # answers are kept per terminal session
    local file="$dir/$(date +%Y%m%d-%H%M%S)-$seq.md"
    mkdir -p "$dir"

    # Detached worker. It ignores Ctrl-C itself (we cancel it explicitly, see
    # below), records luffy's pid, builds the answer under a temporary name and
    # only renames it to *.md when complete, then writes its exit status as the
    # single line we wait on. A "$file.cancel" marker means: discard everything.
    local fd
    # An array: zsh does not word-split an unquoted ${var:+--session $var}.
    local -a session_args=()
    [[ -n ${LUFFY_SESSION:-} ]] && session_args=( --session "$LUFFY_SESSION" )
    exec {fd}< <(
        trap '' INT
        (( think )) && export LUFFY_THINK=1
        local rc
        # LUFFY_STATUS_FILE: luffy writes what it is doing ("reading cli.py", ...) for the spinner.
        LUFFY_STATUS_FILE="$file.status" "$LUFFY_BIN" -p "$question" --plain --no-stdin "${session_args[@]}" </dev/null >"$file.body" 2>"$file.err" &
        print -r -- $! > "$file.pid"
        wait $!
        rc=$?
        if [[ -e $file.cancel ]]; then
            command rm -f "$file.body" "$file.err" "$file.pid" "$file.cancel" "$file.status" "$file.status.tmp"
            print -r -- 130
            exit 0
        fi
        command rm -f "$file.pid" "$file.status" "$file.status.tmp"
        {
            print -r -- "> $oneline"
            print
            if (( rc == 0 )); then
                command cat "$file.body"
            else
                print -r -- "**Luffy failed (exit $rc)**"
                print
                print -r -- '```'
                command cat "$file.err"
                print -r -- '```'
            fi
        } > "$file.part"
        command mv -f "$file.part" "$file"
        command rm -f "$file.body" "$file.err"
        print -r -- $rc
    )

    local -a frames=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )
    local -a phrases=( 'Luffy is thinking' 'Consulting the Grand Line' 'Charting a course' 'Almost at the next island' )
    local i rc="" finished=0 detach=0 cancel=0 phrase key typed="" line room cur step=""
    local short=${oneline[1,40]}
    (( $#oneline > 40 )) && short+='…'
    trap 'cancel=1' INT

    # While waiting, read keys silently so Enter doesn't scroll the spinner.
    # Enter sends the request to the background; Ctrl-C cancels it; anything
    # else you type is kept for the next prompt.
    local saved_tty
    saved_tty=$(stty -g 2>/dev/null)
    [[ -n $saved_tty ]] && stty -echo -icanon min 0 time 0 2>/dev/null

    printf '\033[?25l'    # hide the cursor while the spinner runs
    {
        for (( i = 0; ! detach && ! cancel; i++ )); do
            phrase=${phrases[ (i / 20) % $#phrases + 1 ]}
            # What luffy says it is doing right now ("reading cli.py", "git diff"...).
            # (The file has no trailing newline, so `read` would report failure; use $(<file).)
            if [[ -r $file.status ]]; then
                cur=$(<"$file.status") 2>/dev/null
                [[ -n $cur ]] && step=${cur%%$'\n'*}
            fi
            [[ -n $step ]] && phrase=$step
            (( think )) && phrase="🧠 $phrase"
            # The dim part is cut to the terminal width so it never wraps.
            line="$(( i / 10 ))s · $short · ${think:+think · }⏎ background · ^C cancel"
            room=$(( ${COLUMNS:-80} - $#phrase - 8 ))
            (( room < 10 )) && room=10
            printf '\r\033[2K  \033[1;36m%s\033[0m \033[1m%s…\033[0m \033[2m%s\033[0m' \
                "${frames[i % 10 + 1]}" "$phrase" "${line[1,room]}"
            if (( $+builtins[zselect] )); then
                zselect -t 10 -r $fd 2>/dev/null && { finished=1; break; }
            else
                read -t 0.1 -r -u $fd rc && { finished=1; break; }
            fi
            if read -t 0.02 -k 1 key 2>/dev/null; then
                case $key in
                    $'\n'|$'\r') detach=1 ;;
                    [[:print:]])  typed+=$key ;;
                esac
            fi
        done
    } always {
        [[ -n $saved_tty ]] && stty $saved_tty 2>/dev/null
        printf '\r\033[2K\033[?25h'
    }
    [[ -n $typed ]] && print -z -- "$typed"

    if (( cancel )); then
        _luffy_cancel "$file" $fd
        print -P "  %F{#9399b2}✘ Luffy request cancelled%f"
    elif (( finished )); then
        [[ -z $rc ]] && read -r -u $fd rc
        exec {fd}<&-
        "$LUFFY_BIN" --render "$file"
    else
        # Hand the prompt back now; the zle -F handler announces the answer.
        _LUFFY_JOBS[$fd]="${seq}"$'\t'"${oneline}"
        zle -F $fd _luffy-ask-done 2>/dev/null
        print -P "  %F{#9399b2}⏳ Luffy is still working. You'll get a notice when it's ready%f"
    fi
    return 0
}

# zle -F handler: a background answer finished.
_luffy-ask-done() {
    local fd=$1 rc="" info seq question short msg
    read -r -u $fd rc 2>/dev/null
    zle -F $fd
    exec {fd}<&-

    info=${_LUFFY_JOBS[$fd]}
    unset "_LUFFY_JOBS[$fd]"
    [[ -z $info ]] && return 0
    (( _LUFFY_UNSEEN++ ))
    _luffy_update_state
    seq=${info%%$'\t'*}
    question=${info#*$'\t'}
    short=${question[1,50]}

    if [[ $rc == 0 ]]; then
        msg="✔ Luffy #${seq} is ready: ${short}  (Alt-a to view)"
    else
        msg="✘ Luffy #${seq} failed: ${short}  (Alt-a to see the error)"
    fi

    # A message below the prompt never disturbs what you are typing, and
    # tmux's status line makes sure you notice it.
    [[ -n ${TMUX:-} ]] && command tmux display-message -d 4000 "$msg" 2>/dev/null
    zle reset-prompt 2>/dev/null    # refresh the prompt indicator, then show the message
    zle -M "$msg"
}

# ---------------------------------------------------------------------------
# terminal awareness

# One conversation per terminal session (the tmux session name, or the tty
# outside tmux) and one context file per pane. Always recomputed, never taken
# from the environment: a tmux started from another shell would otherwise hand
# every pane that shell's values.
_luffy_init_session() {
    local sess pane
    if [[ -n ${TMUX:-} ]]; then
        sess=$(command tmux display-message -p '#S' 2>/dev/null)
        pane=${TMUX_PANE#%}
    elif [[ -n ${REX_BLOCK:-} ]] && (( $+commands[rex] )); then
        sess=$(command rex session inspect --json 2>/dev/null \
            | sed -n 's/^ *"label": *"\([^"]*\)".*/\1/p' | head -1)
        pane=${REX_BLOCK#block:}; pane=${pane[-12,-1]}
        [[ -n $sess ]] || sess=${TTY:t}
    else
        sess=${TTY:t}
    fi
    sess=${sess//[^A-Za-z0-9._-]/_}
    [[ -n $sess ]] || sess=default
    export LUFFY_SESSION=$sess
    export LUFFY_CONTEXT_FILE="${XDG_CACHE_HOME:-$HOME/.cache}/luffy/context.${sess}${pane:+.$pane}"
}
_luffy_init_session

typeset -g _LUFFY_CMD="" _LUFFY_LAST_CMD=""
typeset -gi _LUFFY_RAN=0 _LUFFY_START=0 _LUFFY_LAST_STATUS=0 _LUFFY_LAST_DURATION=0

# Remember what is about to run. Luffy's own commands are skipped, so asking
# "why did that fail?" does not replace the failure with the question.
_luffy_preexec() {
    case ${${(z)1}[1]} in
        lask|lview|lreset|luffy|luffy-*) return ;;
    esac
    _LUFFY_CMD=${${1//$'\n'/ }[1,500]}
    _LUFFY_START=$EPOCHSECONDS
    _LUFFY_RAN=1
}

# The state file read by luffy (src/luffy/context.py): key<TAB>value lines.
# The directory is private because command lines can hold secrets.
_luffy_write_context() {
    local file=$LUFFY_CONTEXT_FILE
    [[ -d ${file:h} ]] || command mkdir -p -m 700 -- "${file:h}" 2>/dev/null
    {
        print -r -- "time"$'\t'"$EPOCHSECONDS"
        print -r -- "cwd"$'\t'"$PWD"
        print -r -- "status"$'\t'"$_LUFFY_LAST_STATUS"
        print -r -- "duration"$'\t'"$_LUFFY_LAST_DURATION"
        print -r -- "cmd"$'\t'"$_LUFFY_LAST_CMD"
        if [[ -n ${TMUX:-} && -n ${TMUX_PANE:-} ]]; then
            print -r -- "pane"$'\t'"$TMUX_PANE"
            print -r -- "tmux"$'\t'"${TMUX%%,*}"
        fi
    } >| "$file" 2>/dev/null
}

# Exit statuses that are not failures worth a hint: Ctrl-C, SIGPIPE, SIGTERM,
# Ctrl-Z, and commands that use a non-zero status to answer yes/no.
typeset -g _LUFFY_HINT_QUIET_STATUS=" 130 141 143 148 "
typeset -g _LUFFY_HINT_QUIET_CMDS=" grep egrep fgrep rg diff cmp test [ [[ which type command whence ping curl "

# Runs after every command (not after empty lines or Luffy's own commands).
_luffy_after_command() {
    local status_=$_LUFFY_LAST_STATUS first=${${(z)_LUFFY_LAST_CMD}[1]}
    (( status_ == 0 )) && return 0

    # "Command not found" for something that is really a question: ask Luffy.
    if (( status_ == 127 )) && [[ ${LUFFY_NOT_FOUND_ASK:-1} != 0 ]] \
        && ! _luffy_is_known_command "$first" && _luffy_is_question "$_LUFFY_LAST_CMD" strict; then
        lask "$_LUFFY_LAST_CMD"
        return 0
    fi

    (( status_ == 127 )) && return 0    # command_not_found_handler already helped
    [[ ${LUFFY_HINT:-1} == 0 ]] && return 0
    [[ $_LUFFY_HINT_QUIET_STATUS == *" $status_ "* ]] && return 0
    [[ $_LUFFY_HINT_QUIET_CMDS == *" $first "* ]] && return 0
    print -P "%F{#9399b2}  ↳ exit ${status_} · Alt-Enter asks Luffy why%f"
}

_luffy_is_known_command() {
    [[ -n $1 ]] && (( $+commands[(e)$1] || $+aliases[(e)$1] || $+functions[(e)$1] || $+builtins[(e)$1] ))
}

# zsh looks a command up after forking, so this runs in a subshell: it can only
# print. The shell itself reacts in _luffy_after_command.
command_not_found_handler() {
    if [[ ${LUFFY_NOT_FOUND_ASK:-1} != 0 && -x $LUFFY_BIN ]] && _luffy_is_question "$*" strict; then
        return 127    # a question: stay quiet, Luffy answers it next
    fi
    print -ru2 -- "zsh: command not found: $1"
    if [[ ${LUFFY_SUGGEST:-1} != 0 && -x $LUFFY_BIN && -t 2 && $1 != */* && $1 != *=* ]]; then
        local hint
        hint=$(
            print -rl -- ${(k)commands} ${(k)aliases} ${(k)functions} ${(k)builtins} |
                "$LUFFY_BIN" --suggest "$*" --wait "${LUFFY_SUGGEST_WAIT:-3}" 2>/dev/null
        )
        [[ -n $hint ]] && print -ru2 -P "%F{#9399b2}  ↳ ${hint//\%/%%}%f"
    fi
    return 127
}

# Preload models in the background so the first question is not a cold start
# (Ollama itself unloads them after a few minutes). At most once per 10 minutes.
_luffy_warmup() {
    local which=${LUFFY_WARMUP:-fast}
    [[ $which == off || ! -x $LUFFY_BIN ]] && return 0
    local stamp=${LUFFY_CONTEXT_FILE:h}/warm
    local -a recent
    recent=( $stamp(N.mm-10) )
    (( $#recent )) && return 0
    [[ -d ${stamp:h} ]] || command mkdir -p -m 700 -- "${stamp:h}" 2>/dev/null
    : >| "$stamp"
    command rm -f -- ${LUFFY_CONTEXT_FILE:h}/context.*(N.mw+7)    # panes long gone
    "$LUFFY_BIN" --warmup "$which" >/dev/null 2>&1 &!
}

# ---------------------------------------------------------------------------
# widgets

# The widgets below do not print anything themselves. To leave the question on
# the prompt line without ever executing it, the line is emptied and the text is
# appended to the *prompt string* for one redraw; the line is then submitted
# empty, and _luffy_precmd restores the prompt and runs the action just before
# the next prompt is drawn.
typeset -g _LUFFY_PENDING="" _LUFFY_SAVED_PROMPT="" _LUFFY_SHOWN=""
typeset -gi _LUFFY_DEFERRED=0

# _luffy_defer <action> [text to leave on the prompt line]
_luffy_defer() {
    _LUFFY_PENDING=$1
    _LUFFY_DEFERRED=1
    _LUFFY_SAVED_PROMPT=$PROMPT
    if [[ -n $2 ]]; then
        _LUFFY_SHOWN=${${2//$'\n'/ }//\%/%%}    # one line, % escaped for prompt expansion
        if [[ -o prompt_subst ]]; then
            # By reference, so $(...) or `...` in the question is never evaluated.
            PROMPT+='%F{#89dceb}${_LUFFY_SHOWN}%f'
        else
            PROMPT+="%F{#89dceb}${_LUFFY_SHOWN}%f"
        fi
    fi
    BUFFER=''
    zle reset-prompt
    zle accept-line
}

_luffy_precmd() {
    local last=$?    # keep $? intact for the prompt's status segment
    if (( _LUFFY_RAN )); then
        _LUFFY_RAN=0
        _LUFFY_LAST_STATUS=$last
        _LUFFY_LAST_CMD=$_LUFFY_CMD
        _LUFFY_LAST_DURATION=$(( EPOCHSECONDS - _LUFFY_START ))
        _luffy_write_context
        _luffy_after_command
    fi
    if (( _LUFFY_DEFERRED )); then
        PROMPT=$_LUFFY_SAVED_PROMPT
        _LUFFY_DEFERRED=0
        local action=$_LUFFY_PENDING
        _LUFFY_PENDING=""
        case ${action%%$'\t'*} in
            ask)  lask "${action#*$'\t'}" ;;
            view) lview ;;
        esac
    fi
    _luffy_update_state
    return $last
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _luffy_precmd
add-zsh-hook preexec _luffy_preexec

luffy-ask-widget() {
    local question=$BUFFER
    question=${question##[[:space:]]#}
    question=${question%%[[:space:]]#}
    if [[ $question == /think ]]; then
        zle -M "luffy: type your question after /think"
        return 0
    fi
    if [[ -z $question ]]; then
        if (( _LUFFY_LAST_STATUS != 0 )) && [[ -n $_LUFFY_LAST_CMD ]]; then
            question="Why did \`${_LUFFY_LAST_CMD[1,200]}\` fail (exit ${_LUFFY_LAST_STATUS}), and how do I fix it?"
        else
            zle -M "luffy: type a question first (after a failed command, Alt-Enter alone asks why it failed)"
            return 0
        fi
    fi
    # Recallable with Up (and re-asks when run), without echoing it now.
    print -sr -- "lask ${(qq)question}"
    _luffy_defer "ask"$'\t'"$question" "$question"
}

luffy-view-widget() {
    if ! _luffy_latest; then
        zle -M "luffy: no saved answers yet (Alt-Enter asks one)"
        return 0
    fi
    if [[ -n ${TMUX:-} || -n ${REX_BLOCK:-} ]]; then
        # The popup is drawn by tmux/Rex, so the prompt underneath is untouched.
        _luffy_show "$REPLY"
        zle reset-prompt 2>/dev/null    # the "answer waiting" marker is gone
    else
        # Don't lose anything typed: hand it back at the next prompt.
        [[ -n $BUFFER ]] && print -z -- "$BUFFER"
        _luffy_defer "view"
    fi
}

# ---------------------------------------------------------------------------
# syntax highlighting: don't paint a question red
#
# zsh-syntax-highlighting marks the first word of "what is raft" as an unknown
# command, which makes a question for Luffy look like a typo. This extra
# highlighter runs after the main one and re-tints such lines.

typeset -gA ZSH_HIGHLIGHT_STYLES
ZSH_HIGHLIGHT_STYLES[luffy:question]='fg=#89dceb,italic'
# Words that are real commands on some systems but almost always start a question.
typeset -g LUFFY_QUESTION_STARTERS=" what who which explain "
typeset -g LUFFY_QUESTION_WORDS=" what whats why how when where who whom whose which can could should would will is are was were does do did explain show tell give list summarize summarise write help describe compare define please hey hi "

_zsh_highlight_highlighter_luffy_predicate() {
    [[ $BUFFER == *[[:space:]]* ]]
}

# Does this line look like a question for Luffy rather than a command?
#   _luffy_is_question <line>          loose: used to tint the line while typing
#   _luffy_is_question <line> strict   must start with a question word and have
#                                      3+ words: used to decide to run it as a
#                                      question after "command not found"
_luffy_is_question() {
    emulate -L zsh
    local -a words
    local line=$1
    # A leading "/think " only switches thinking on; judge the rest.
    if [[ $line == /think[[:space:]]* ]]; then
        line=${line#/think}
        while [[ $line == [[:space:]]* ]]; do line=${line#?}; done
    fi
    words=( ${(z)line} )
    local first=${words[1]}
    [[ -z $first ]] && return 1
    local lower=${(L)first}

    if [[ $2 == strict ]]; then
        (( $#words >= 3 )) && [[ $LUFFY_QUESTION_WORDS == *" $lower "* ]] && [[ $first != *[=/]* ]]
        return
    fi

    # A path, assignment, variable, quote or glob is never a question.
    [[ $first == [./~\$\"\'\(\{\[\<\>\\!#]* || $first == *=* || $first == */* ]] && return 1

    # Is the first word a real command? These are exact-match string lookups,
    # never arithmetic. `reswords` is a plain array (not a hash), and zsh
    # evaluates array subscripts as math, so a word like `hi!` used to print
    # "bad math expression" errors while typing; hence the (Ie) index lookup.
    local known="${+commands[(e)$first]}${+aliases[(e)$first]}${+functions[(e)$first]}${+builtins[(e)$first]}"
    [[ ${reswords[(Ie)$first]} != 0 ]] && known+=1
    if [[ $known == *1* ]]; then
        # A real command. A few of these (e.g. macOS's `what`) are nearly always
        # the start of a question when followed by several words.
        [[ $LUFFY_QUESTION_STARTERS == *" $lower "* ]] && (( $#words >= 3 )) || return 1
    elif (( $#words < 4 )) && [[ $LUFFY_QUESTION_WORDS != *" $lower "* ]]; then
        return 1    # unknown command, but not question-like: keep the normal error colour
    fi
    return 0
}

_zsh_highlight_highlighter_luffy_paint() {
    _luffy_is_question "$BUFFER" || return
    _zsh_highlight_add_highlight 0 $#BUFFER luffy:question
}

# Registered before the plugin loads (it keeps a non-empty list); if the plugin
# is already loaded, append instead.
typeset -ga ZSH_HIGHLIGHT_HIGHLIGHTERS
if (( ! ${ZSH_HIGHLIGHT_HIGHLIGHTERS[(Ie)luffy]} )); then
    (( $#ZSH_HIGHLIGHT_HIGHLIGHTERS )) || ZSH_HIGHLIGHT_HIGHLIGHTERS=( main )
    ZSH_HIGHLIGHT_HIGHLIGHTERS+=( luffy )
fi

if [[ -o interactive && -o zle && -x $LUFFY_BIN ]]; then
    zle -N luffy-ask-widget
    zle -N luffy-view-widget
    bindkey -M emacs '^[^M' luffy-ask-widget    # Alt-Enter (Option-Enter)
    bindkey -M emacs '^[a'  luffy-view-widget   # Alt-a (replaces accept-and-hold)
    _luffy_warmup
fi
