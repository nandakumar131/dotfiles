# Sanity checks for the dotfiles. Run: make check
SHELL := /bin/bash

BASH_SCRIPTS := $(shell grep -lE '^\#!.*(env bash|/bash)' bin/* *.sh lib/*.sh 2>/dev/null)
ZSH_FILES    := config/zsh/zshrc config/zsh/alias config/zsh/functions lib/cheatsheet.sh lib/luffy.sh
TMUX_SOCKET  := dotfiles-check

.PHONY: check zsh bash tmux data cheatsheet tests

check: zsh bash tmux data cheatsheet tests
	@echo "all checks passed"

zsh:
	@echo "==> zsh syntax"
	@for f in $(ZSH_FILES); do zsh -n $$f || exit 1; done

bash:
	@echo "==> bash syntax + shellcheck"
	@for f in $(BASH_SCRIPTS); do bash -n $$f || exit 1; done
	@if command -v shellcheck >/dev/null; then shellcheck -S warning $(BASH_SCRIPTS); \
	else echo "   shellcheck not installed, skipping"; fi

# Loads the config on a throwaway tmux server (separate socket) and fails on
# any error it prints.
tmux:
	@echo "==> tmux config"
	@if command -v tmux >/dev/null; then \
	  out=$$(tmux -L $(TMUX_SOCKET) -f config/tmux/tmux.conf new-session -d -s check 2>&1); rc=$$?; \
	  tmux -L $(TMUX_SOCKET) kill-server 2>/dev/null; \
	  if [ $$rc -ne 0 ] || [ -n "$$out" ]; then echo "$$out"; exit 1; fi; \
	else echo "   tmux not installed, skipping"; fi

data:
	@echo "==> toml / json"
	@python3 -I -c 'import glob, json, tomllib; \
	[tomllib.load(open(f, "rb")) for f in glob.glob("config/**/*.toml", recursive=True)]; \
	[json.load(open(f)) for f in ("config/karabiner/karabiner.json", "config/zed/settings.json", "config/zed/keymap.json")]'

# The popup renders its rows from the markdown: make sure that still works and
# that every table row has exactly 4 columns.
cheatsheet:
	@echo "==> cheatsheet"
	@n=$$(TERMINAL_CHEATSHEET_FILE=lib/docs/cheatsheet.md zsh -c 'source lib/cheatsheet.sh; _terminal_cheatsheet_render' | wc -l); \
	if [ $$n -lt 50 ]; then echo "   only $$n lines rendered"; exit 1; fi; echo "   $$n lines rendered"
	@bad=$$(awk '/^\|/ && !/^\|[-| ]+\|$$/ { if (gsub(/\|/, "|") != 5) print NR": "$$0 }' lib/docs/cheatsheet.md); \
	if [ -n "$$bad" ]; then echo "   rows without 4 columns:"; echo "$$bad"; exit 1; fi

# Behaviour tests (Rex launcher, prompt helpers, ...).
tests:
	@echo "==> behaviour tests"
	@for t in tests/*.bash; do [ ! -f "$$t" ] || bash "$$t" || exit 1; done
	@for t in tests/*.zsh; do [ ! -f "$$t" ] || zsh "$$t" || exit 1; done
