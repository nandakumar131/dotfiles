# Ask Luffy from the command line without leaving the prompt (sourced by zshrc).
#
#   Alt-Enter   ask Luffy what you typed instead of running it as a command.
#               Your question stays on the prompt line but is never executed:
#               the ask runs just before the next prompt. The question is the first line of the
#               answer, and `lask '<question>'` goes into history (Up + Enter
#               re-asks). A spinner shows the question for up to LUFFY_ASK_WAIT
#               ticks (0.1s each, default 30s):
#                 - answered in time  -> the answer is printed
#                 - still working     -> you get your prompt back, and a notice
#                                        appears when the answer is ready
#               Enter or Ctrl-C during the wait gives the prompt back; Luffy
#               keeps working. Keys typed meanwhile are kept for the next prompt.
#   Alt-a       view the latest answer (tmux popup, or a pager outside tmux).
#   Ctrl-x a    turn what you typed into a shell command: describe what you want
#               ("find files over 100MB"), press Ctrl-x a, and the line is
#               replaced by a command to review. It is never run for you; undo
#               (Ctrl-_) brings your sentence back. Commands that look risky
#               (rm -rf, sudo, dd, ...) get a warning. Any key cancels the wait.
#
#   lask <question>   same as Alt-Enter, from a script or by hand
#   lview [file]      view an answer (default: the latest)
#   luffy-answers     fzf picker over every saved answer
#   luffy-questions   questions still being answered, or answered but not viewed yet (-a: all)
#
# Answers are saved as Markdown in ~/.local/share/luffy/answers/. A file only
# appears there once the answer is complete.
#
# Everything is a normal command on purpose: drawing from inside the line
# editor breaks with multi-line prompts (starship), which wipe the output.
#
# While typing, a line that looks like a question (starts with what/why/how/...
# or is 4+ words and not a command) is tinted instead of shown as an error, so
# you can tell it is meant for Luffy. See _zsh_highlight_highlighter_luffy_paint.

typeset -g LUFFY_BIN="${LUFFY_BIN:-${${(%):-%x}:A:h:h}/bin/luffy}"
typeset -g LUFFY_ANSWERS_DIR="${LUFFY_ANSWERS_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/luffy/answers}"
typeset -gi LUFFY_ASK_WAIT="${LUFFY_ASK_WAIT:-300}"
typeset -gi _LUFFY_SEQ=0
typeset -gA _LUFFY_JOBS   # fd -> "seq<TAB>question"

zmodload zsh/zselect 2>/dev/null
zmodload zsh/system 2>/dev/null      # $sysparams[pid]
zmodload zsh/datetime 2>/dev/null    # strftime, $EPOCHSECONDS

# ---------------------------------------------------------------------------
# viewing

_luffy_latest() {
    local -a files
    files=( "$LUFFY_ANSWERS_DIR"/*.md(N.om[1]) )
    REPLY=${files[1]}
    [[ -n $REPLY ]]
}

# Render a saved answer in a tmux popup, or a pager outside tmux.
_luffy_show() {
    local file=$1
    : > "$file.seen"    # viewed: no longer "pending" for luffy-questions
    if [[ -n ${TMUX:-} ]]; then
        command tmux display-popup -E -w 90% -h 85% -b rounded -T ' luffy answer (q: close) ' \
            "${(q)LUFFY_BIN} --render ${(q)file} | less -R"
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

luffy-answers() {
    (( $+commands[fzf] )) || { print -u2 'luffy-answers needs fzf'; return 127 }
    local -a files
    files=( "$LUFFY_ANSWERS_DIR"/*.md(N.om) )
    (( $#files )) || { print -u2 'no saved answers yet'; return 1 }
    local pick f
    pick=$(
        for f in $files; do
            print -r -- "$f"$'\t'"$(head -1 "$f" | sed 's/^> //')"
        done | fzf --delimiter=$'\t' --with-nth=2 --prompt='answers > ' \
            --preview="${(q)LUFFY_BIN} --render {1}" --preview-window=right,70%,wrap
    ) || return 0
    _luffy_show "${pick%%$'\t'*}"
}

# List questions that are still being answered, or answered but not yet viewed.
#   luffy-questions        in progress + ready/failed and not yet viewed
#   luffy-questions -a     also the ones you have already viewed
# A question counts as viewed once its answer was printed inline, or shown by
# Alt-a / lview / luffy-answers. Questions whose worker died with its terminal
# are reported once as "interrupted" and then forgotten.
luffy-questions() {
    emulate -L zsh
    local all=0
    case $1 in
        -a|--all) all=1 ;;
        '') ;;
        *) print -u2 'usage: luffy-questions [-a|--all]'; return 2 ;;
    esac

    local dir=$LUFFY_ANSWERS_DIR f base q pid info epoch label
    local -a rows stale
    local now=$EPOCHSECONDS

    for f in "$dir"/*.md.running(N); do
        [[ -e ${f%.running} ]] && continue            # finished a moment ago
        info=$(<"$f")
        pid=${info%%$'\t'*}
        q=${info#*$'\t'}
        base=${${f:t}%.md.running}
        strftime -r -s epoch '%Y%m%d-%H%M%S' "${base%-*}" 2>/dev/null || epoch=$now
        if [[ $pid == <-> ]] && kill -0 $pid 2>/dev/null; then
            rows+=( "$epoch"$'\t'"progress"$'\t'"$q" )
        else
            rows+=( "$epoch"$'\t'"interrupted"$'\t'"$q" )
            stale+=( "$f" )
        fi
    done

    for f in "$dir"/*.md(N); do
        [[ -e $f.seen ]] && (( ! all )) && continue
        q=$(head -1 "$f"); q=${q#> }
        base=${${f:t}%.md}
        strftime -r -s epoch '%Y%m%d-%H%M%S' "${base%-*}" 2>/dev/null || epoch=$now
        if grep -q '^\*\*Luffy failed' "$f" 2>/dev/null; then
            label=failed
        elif [[ -e $f.seen ]]; then
            label=viewed
        else
            label=ready
        fi
        rows+=( "$epoch"$'\t'"$label"$'\t'"$q" )
    done

    if (( ! $#rows )); then
        print 'No pending or in-progress questions.'
    else
        local row age icon color reset='' width=$(( ${COLUMNS:-100} - 26 ))
        local use_color=0
        [[ -t 1 && -z ${NO_COLOR:-} ]] && use_color=1
        (( width < 20 )) && width=20
        for row in ${(o)rows}; do
            epoch=${row%%$'\t'*}
            label=${${row#*$'\t'}%%$'\t'*}
            q=${row##*$'\t'}
            # Only shorten for a terminal; piped output keeps the full question.
            [[ -t 1 ]] && (( $#q > width )) && q="${q[1,width-1]}…"
            age=$(( now - epoch ))
            if   (( age < 60 ));    then age="${age}s"
            elif (( age < 3600 ));  then age="$(( age / 60 ))m"
            elif (( age < 86400 )); then age="$(( age / 3600 ))h"
            else                         age="$(( age / 86400 ))d"
            fi
            case $label in
                progress)    icon='⏳'; label='in progress'; color=$'\033[33m' ;;
                ready)       icon='✔';  color=$'\033[32m' ;;
                viewed)      icon='·';  color=$'\033[2m' ;;
                failed)      icon='✘';  color=$'\033[31m' ;;
                interrupted) icon='✘';  color=$'\033[31m' ;;
            esac
            (( use_color )) && reset=$'\033[0m' || color=''
            printf '%s%s %-12s%s %4s  %s\n' "$color" "$icon" "$label" "$reset" "$age" "$q"
        done
        [[ -t 1 ]] && print -u2 -P '%F{8}Alt-a shows the latest answer; luffy-answers browses them all.%f'
    fi

    # Report interrupted jobs once, then forget them.
    for f in $stale; do
        command rm -f -- "$f" "${f%.running}.body" "${f%.running}.err" "${f%.running}.part"
    done
    return 0
}

# ---------------------------------------------------------------------------
# asking

lask() {
    emulate -L zsh
    setopt local_traps

    local question="$*"
    question=${question##[[:space:]]#}
    question=${question%%[[:space:]]#}
    if [[ -z $question ]]; then
        print -u2 'usage: lask <question>'
        return 2
    fi
    if [[ ! -x $LUFFY_BIN ]]; then
        print -u2 "luffy: $LUFFY_BIN not found"
        return 127
    fi

    local oneline=${question//$'\n'/ }
    local seq=$(( ++_LUFFY_SEQ ))
    local file="$LUFFY_ANSWERS_DIR/$(date +%Y%m%d-%H%M%S)-$seq.md"
    mkdir -p "$LUFFY_ANSWERS_DIR"

    # Detached worker. It ignores Ctrl-C (so stopping the wait never kills it),
    # builds the answer under a temporary name and only renames it to *.md when
    # complete, then writes its exit status as the single line we wait on.
    local fd
    exec {fd}< <(
        trap '' INT
        local rc
        # Marks the question as in progress; the pid lets luffy-questions tell a
        # live job from one killed with its terminal.
        print -r -- "${sysparams[pid]}"$'\t'"$oneline" > "$file.running"
        "$LUFFY_BIN" -p "$question" --plain --no-stdin </dev/null >"$file.body" 2>"$file.err"
        rc=$?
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
        command rm -f "$file.body" "$file.err" "$file.running"
        print -r -- $rc
    )

    local -a frames=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )
    local -a phrases=( 'Luffy is thinking' 'Consulting the Grand Line' 'Charting a course' 'Almost at the next island' )
    local i rc="" finished=0 detach=0 phrase key typed=""
    local short=${oneline[1,40]}
    (( $#oneline > 40 )) && short+='…'
    trap 'detach=1' INT

    # While waiting, read keys silently so Enter doesn't scroll the spinner.
    # Enter stops the wait (like Ctrl-C); anything else you type is kept for
    # the next prompt.
    local saved_tty
    saved_tty=$(stty -g 2>/dev/null)
    [[ -n $saved_tty ]] && stty -echo -icanon min 0 time 0 2>/dev/null

    printf '\033[?25l'    # hide the cursor while the spinner runs
    {
        for (( i = 0; i < LUFFY_ASK_WAIT && ! detach; i++ )); do
            phrase=${phrases[ (i / 20) % $#phrases + 1 ]}
            printf '\r\033[2K  \033[1;36m%s\033[0m \033[1m%s…\033[0m \033[2m%ds · %s\033[0m' \
                "${frames[i % 10 + 1]}" "$phrase" $(( i / 10 )) "$short"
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

    if (( finished )); then
        [[ -z $rc ]] && read -r -u $fd rc
        exec {fd}<&-
        : > "$file.seen"
        "$LUFFY_BIN" --render "$file"
    else
        # Hand the prompt back now; the zle -F handler announces the answer.
        _LUFFY_JOBS[$fd]="${seq}"$'\t'"${oneline}"
        zle -F $fd _luffy-ask-done 2>/dev/null
        print -P "  %F{8}⏳ Luffy is still working. You'll get a notice when it's ready%f"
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
    zle -M "$msg"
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
    return $last
}

autoload -Uz add-zsh-hook
add-zsh-hook precmd _luffy_precmd

luffy-ask-widget() {
    local question=$BUFFER
    question=${question##[[:space:]]#}
    question=${question%%[[:space:]]#}
    [[ -z $question ]] && return 0
    # Recallable with Up (and re-asks when run), without echoing it now.
    print -sr -- "lask ${(qq)question}"
    _luffy_defer "ask"$'\t'"$question" "$question"
}

# Natural language -> command. Replaces the line with a suggested command and
# leaves running it (or not) to you. Uses `luffy --command`: no tools, no notes.
luffy-cmd-widget() {
    local request=$BUFFER
    request=${request##[[:space:]]#}
    request=${request%%[[:space:]]#}
    [[ -z $request ]] && return 0
    if [[ ! -x $LUFFY_BIN ]]; then
        zle -M "luffy: $LUFFY_BIN not found"
        return 1
    fi

    local out err fd
    out=$(command mktemp "${TMPDIR:-/tmp}/luffy-cmd.XXXXXX") || return 1
    err="$out.err"
    exec {fd}< <(
        trap '' INT
        "$LUFFY_BIN" -p "$request" --command --no-stdin </dev/null >"$out" 2>"$err"
        print -r -- $?
    )

    local -a frames=( '⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏' )
    local i rc="" key="" finished=0 cancelled=0
    for (( i = 0; i < 600; i++ )); do
        zle -M "${frames[i % 10 + 1]} Luffy is writing a command…  (any key cancels)"
        zle -R
        if (( $+builtins[zselect] )); then
            zselect -t 10 -r $fd 2>/dev/null && { finished=1; break; }
        else
            read -t 0.1 -r -u $fd rc && { finished=1; break; }
        fi
        if read -t 0.02 -k 1 key 2>/dev/null; then
            zle -U -- "$key"
            cancelled=1
            break
        fi
    done

    local cmd="" msg=""
    if (( finished )); then
        [[ -z $rc ]] && read -r -u $fd rc
        cmd=$(<"$out")
        if [[ $rc != 0 || -z $cmd ]]; then
            msg="luffy: no command (${$(head -1 "$err" 2>/dev/null):-the model returned nothing})"
            cmd=""
        fi
    fi
    exec {fd}<&-
    command rm -f "$out" "$err"

    if (( cancelled )); then
        zle -M "luffy: cancelled"
        return 0
    fi
    if [[ -z $cmd ]]; then
        zle -M "${msg:-luffy: timed out}"
        return 0
    fi
    if [[ $cmd == '# '* ]]; then
        zle -M "Luffy: ${cmd#\# }"    # "can't be done with a shell command": leave the line alone
        return 0
    fi

    BUFFER=$cmd
    CURSOR=$#BUFFER
    # Flag commands that delete, escalate, overwrite devices or pipe into a shell.
    local danger_re='(^|[;&|[:space:](])(rm|sudo|mkfs[.[:alnum:]]*|shred|truncate)([[:space:]]|$)'
    danger_re+='|dd[[:space:]]+(if|of)=|>[[:space:]]*/dev/(r?disk|sd|nvme|hd|mmcblk|sr)|chmod[[:space:]]+-R|chown[[:space:]]+-R'
    danger_re+='|git[[:space:]]+(push|reset[[:space:]]+--hard)|--force|\|[[:space:]]*(sh|bash|zsh)([[:space:]]|$)'
    if [[ $cmd =~ $danger_re ]]; then
        zle -M "⚠ Review before running: this command looks destructive.  (Ctrl-_ restores your sentence)"
    else
        zle -M "Review, edit, then Enter to run.  (Ctrl-_ restores your sentence)"
    fi
}

luffy-view-widget() {
    if ! _luffy_latest; then
        zle -M "luffy: no saved answers yet (Alt-Enter asks one)"
        return 0
    fi
    if [[ -n ${TMUX:-} ]]; then
        # The popup is drawn by tmux, so the prompt underneath is untouched.
        _luffy_show "$REPLY"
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

_zsh_highlight_highlighter_luffy_paint() {
    emulate -L zsh
    local -a words
    words=( ${(z)BUFFER} )
    local first=${words[1]}
    [[ -z $first ]] && return
    local lower=${(L)first}

    # A path, assignment, variable, quote or glob is never a question.
    [[ $first == [./~\$\"\'\(\{\[\<\>\\!#]* || $first == *=* || $first == */* ]] && return

    # Is the first word a real command? These are exact-match string lookups,
    # never arithmetic. `reswords` is a plain array (not a hash), and zsh
    # evaluates array subscripts as math, so a word like `hi!` used to print
    # "bad math expression" errors while typing; hence the (Ie) index lookup.
    local known="${+commands[(e)$first]}${+aliases[(e)$first]}${+functions[(e)$first]}${+builtins[(e)$first]}"
    [[ ${reswords[(Ie)$first]} != 0 ]] && known+=1
    if [[ $known == *1* ]]; then
        # A real command. A few of these (e.g. macOS's `what`) are nearly always
        # the start of a question when followed by several words.
        [[ $LUFFY_QUESTION_STARTERS == *" $lower "* ]] && (( $#words >= 3 )) || return
    elif (( $#words < 4 )) && [[ $LUFFY_QUESTION_WORDS != *" $lower "* ]]; then
        return    # unknown command, but not question-like: keep the normal error colour
    fi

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
    zle -N luffy-cmd-widget
    bindkey -M emacs '^[^M' luffy-ask-widget    # Alt-Enter (Option-Enter)
    bindkey -M emacs '^[a'  luffy-view-widget   # Alt-a (replaces accept-and-hold)
    bindkey -M emacs '^Xa'  luffy-cmd-widget    # Ctrl-x a: sentence -> command
fi
