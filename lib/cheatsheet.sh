typeset -g TERMINAL_CHEATSHEET_SCRIPT="${${(%):-%x}:A}"
typeset -g TERMINAL_CHEATSHEET_FILE="${TERMINAL_CHEATSHEET_FILE:-${TERMINAL_CHEATSHEET_SCRIPT:h}/docs/cheatsheet.md}"

# Turn the markdown tables into aligned, coloured lines: one per shortcut,
# prefixed with its section heading so searching matches the heading too.
# Long actions are word-wrapped to the terminal width, and the continuation
# lines keep the column separators so the text stays under ACTION.
# With nul=1 every shortcut (all its lines) ends in a NUL, for fzf --read0.
_terminal_cheatsheet_render() {
    local cols=${TERMINAL_CHEATSHEET_COLS:-}
    [[ -n $cols ]] || cols=$({ command stty size </dev/tty } 2>/dev/null | awk '{print $2}')
    [[ $cols == <-> ]] || cols=${COLUMNS:-120}
    local have_luffy=0
    (( $+commands[luffy] )) && have_luffy=1
    awk -v cols="$cols" -v nul="${1:-0}" -v have_luffy="$have_luffy" '
    function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
    function clean(s) { gsub(/`/, "", s); gsub(/\*\*/, "", s); return trim(s) }
    function wrap(s, w, out,   n, words, i, line, m) {
        n = split(s, words, " "); line = ""; m = 0
        for (i = 1; i <= n; i++) {
            if (line != "" && length(line) + 1 + length(words[i]) > w) { out[++m] = line; line = words[i] }
            else line = (line == "" ? words[i] : line " " words[i])
        }
        out[++m] = line
        return m
    }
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
        if (!have_luffy && t ~ /luffy/) next      # optional dependency not installed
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
        aw = cols - (ws + wk + wo + wt + 12) - 4
        if (aw < 30) aw = 30
        printf "\033[1m%s │ %s │ %s │ %s │ %s\033[0m", pad("SECTION", ws), pad("KEYS", wk), pad("ORIGIN", wo), pad("TOOL", wt), "ACTION"
        printf (nul ? "\001" : "\n")
        printf "\033[2m%s─┼─%s─┼─%s─┼─%s─┼─%s\033[0m", rule(ws), rule(wk), rule(wo), rule(wt), rule(aw)
        printf (nul ? "\001" : "\n")
        d = "\033[2m│\033[0m"
        for (i = 1; i <= rows; i++) {
            m = wrap(A[i], aw, L)
            for (j = 1; j <= m; j++) {
                if (j == 1)
                    printf "\033[36m%s\033[0m %s \033[1;33m%s\033[0m %s %s%s\033[0m %s \033[2m%s\033[0m %s %s", \
                        pad(S[i], ws), d, pad(K[i], wk), d, originColor(O[i]), pad(O[i], wo), d, pad(T[i], wt), d, L[j]
                else
                    printf "%s %s %s %s %s %s %s %s %s", pad("", ws), d, pad("", wk), d, pad("", wo), d, pad("", wt), d, L[j]
                if (j < m) printf "\n"
            }
            printf (nul ? "\001" : "\n")
        }
    }' "$TERMINAL_CHEATSHEET_FILE"
}

# Run the fzf picker in the current terminal.
_terminal_cheatsheet_fzf() {
    local picker_status=0

    _terminal_cheatsheet_render 1 | tr '\001' '\0' | command fzf --height=100% \
        --read0 \
        --ansi \
        --header-lines=2 \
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
