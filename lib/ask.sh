# shellcheck shell=bash
# Shared by lcommit and lreview: ask Luffy one stateless question while showing
# what it is doing, and let Ctrl-C cancel. Source it, then:
#
#   luffy_find || exit        # sets $LUFFY
#   luffy_ask "<prompt>" out  # answer in the file `out`; returns luffy's status
#
# Luffy writes its current step ("git staged_diff", "reading cli.py"...) to a
# status file, which the spinner shows.

luffy_find() {
  LUFFY="${LUFFY_BIN:-$(command -v luffy || true)}"
  if [ -z "$LUFFY" ]; then
    echo "${0##*/}: luffy is not installed (run ~/.dotfiles/install.sh)" >&2
    return 127
  fi
}

luffy_ask() {
  local prompt=$1 out=$2 pid step i=0 rc
  local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  : >"$out.status"
  LUFFY_STATUS_FILE="$out.status" "$LUFFY" -p "$prompt" --plain --no-stdin --no-context \
    >"$out" 2>"$out.err" </dev/null &
  pid=$!
  if [ -t 2 ]; then
    trap 'kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; printf "\r\033[2K\033[?25h" >&2; echo "cancelled" >&2; exit 130' INT
    printf '\033[?25l' >&2
    while kill -0 "$pid" 2>/dev/null; do
      step=$(cat "$out.status" 2>/dev/null)
      printf '\r\033[2K  \033[1;36m%s\033[0m \033[1m%s…\033[0m \033[2m· ^C cancel\033[0m' \
        "${frames[i % 10]}" "${step:-thinking}" >&2
      i=$((i + 1))
      sleep 0.1
    done
    printf '\r\033[2K\033[?25h' >&2
    trap - INT
  fi
  wait "$pid"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "${0##*/}: luffy failed (exit $rc)" >&2
    sed 's/^/  /' "$out.err" >&2
  fi
  rm -f "$out.status" "$out.err"
  return "$rc"
}
