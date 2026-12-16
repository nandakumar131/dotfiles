typeset -g TERMINAL_CHEATSHEET_SCRIPT="${${(%):-%x}:A}"
typeset -g TERMINAL_CHEATSHEET_FILE="${TERMINAL_CHEATSHEET_FILE:-${TERMINAL_CHEATSHEET_SCRIPT:h}/docs/cheatsheet.md}"

# Turn the markdown tables into aligned, coloured lines: one per shortcut,
# prefixed with its section heading so searching matches the heading too.
_terminal_cheatsheet_render() {
    awk '
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    function clean(s) { gsub(/`/, "", s); gsub(/\*\*/, "", s); return trim(s) }
    function pad(s, w) { return s sprintf("%" (w - length(s)) "s", "") }
    function originColor(o) {
        if (o ~ /^custom/)   return "\033[32m"
        if (o ~ /^override/) return "\033[31m"
        if (o ~ /^plugin/)   return "\033[35m"
        return "\033[2m"
    }
    /^## / {
        skip = ($0 ~ /<!--[ \t]*disabled[ \t]*-->/)
        section = $0; sub(/^## /, "", section); sub(/  .*/, "", section)
        intable = 0; next
    }
    /^\|/ {
        if ($0 ~ /^\|[-| ]+\|$/) next
        if (!intable) { intable = 1; next }          # skip header row
        if (skip) next
        n = split($0, c, "|")
        k = clean(c[2]); a = clean(c[3]); t = clean(c[4]); o = clean(c[5])
        if (k == "") next
        if (match(o, / \(.*\)$/)) { a = a " " substr(o, RSTART + 1); o = substr(o, 1, RSTART - 1) }
        rows++; S[rows] = section; K[rows] = k; O[rows] = o; T[rows] = t; A[rows] = a
        if (length(section) > ws) ws = length(section)
        if (length(k) > wk) wk = length(k)
        if (length(o) > wo) wo = length(o)
        if (length(t) > wt) wt = length(t)
        next
    }
    /^- / && section ~ /^Known/ && !skip {
        rows++; S[rows] = "Notes"; K[rows] = ""; O[rows] = "note"; T[rows] = ""
        x = $0; sub(/^- /, "", x); A[rows] = clean(x)
        if (5 > ws) ws = 5
        next
    }
    { intable = 0 }
    function rule(w,   r, j) { r = ""; for (j = 0; j < w; j++) r = r "─"; return r }
    END {
        if (ws < 7) ws = 7; if (wk < 4) wk = 4; if (wo < 6) wo = 6; if (wt < 4) wt = 4
        printf "\033[1m%s │ %s │ %s │ %s │ %s\033[0m\n", pad("SECTION", ws), pad("KEYS", wk), pad("ORIGIN", wo), pad("TOOL", wt), "ACTION"
        printf "\033[2m%s─┼─%s─┼─%s─┼─%s─┼─%s\033[0m\n", rule(ws), rule(wk), rule(wo), rule(wt), rule(40)
        for (i = 1; i <= rows; i++)
            printf "\033[36m%s\033[0m \033[2m│\033[0m \033[1;33m%s\033[0m \033[2m│\033[0m %s%s\033[0m \033[2m│\033[0m \033[2m%s\033[0m \033[2m│\033[0m %s\n",
                pad(S[i], ws), pad(K[i], wk), originColor(O[i]), pad(O[i], wo), pad(T[i], wt), A[i]
    }' "$TERMINAL_CHEATSHEET_FILE"
}

# Run the fzf picker in the current terminal.
_terminal_cheatsheet_fzf() {
    local picker_status=0

    _terminal_cheatsheet_render | command fzf --height=100% \
        --ansi \
        --header-lines=2 \
        --wrap \
        --layout=reverse \
        --exact \
        --tiebreak=begin,length \
        --no-multi \
        --preview='' \
        --prompt='shortcuts > ' \
        --query="${1:-}" \
        --bind='enter:abort,esc:abort,ctrl-c:abort' \
        > /dev/null || picker_status=$?

    (( picker_status == 130 )) && return 0
    return "$picker_status"
}

terminal-cheatsheet() {
    if (( ! $+commands[fzf] )); then
        print -u2 'The terminal cheatsheet requires fzf.'
        return 127
    fi

    if [[ ! -r "$TERMINAL_CHEATSHEET_FILE" ]]; then
        print -u2 -- "Cannot read cheatsheet: $TERMINAL_CHEATSHEET_FILE"
        return 1
    fi

    # Inside tmux, show it in a popup that runs this script directly.
    if [[ -n ${TMUX:-} && -z ${TERMINAL_CHEATSHEET_IN_POPUP:-} ]]; then
        command tmux display-popup -E -w 90% -h 85% -b rounded \
            -T ' shortcuts ' \
            -e TERMINAL_CHEATSHEET_IN_POPUP=1 \
            -e "TERMINAL_CHEATSHEET_QUERY=${1:-}" \
            "zsh ${(q)TERMINAL_CHEATSHEET_SCRIPT}"
        return 0
    fi

    _terminal_cheatsheet_fzf "$@"
}

terminal-cheatsheet-widget() {
    if [[ -z "$BUFFER" ]]; then
        zle -I
        terminal-cheatsheet
        zle reset-prompt
    else
        zle self-insert
    fi
}

if [[ -o interactive && -o zle ]]; then
    zle -N terminal-cheatsheet-widget
    bindkey -M emacs '?' terminal-cheatsheet-widget
fi

# Executed directly (e.g. from the tmux popup) rather than sourced.
if [[ ${ZSH_EVAL_CONTEXT:-} != *:file* && ${ZSH_EVAL_CONTEXT:-} != *:file:* ]]; then
    _terminal_cheatsheet_fzf "${TERMINAL_CHEATSHEET_QUERY:-}"
fi
