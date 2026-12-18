# Shortcuts & Keybindings Cheatsheet

Opened by `?` on an empty prompt (`lib/cheatsheet.sh`). Type to search; every row carries its tool and origin, so `tmux custom` or `zsh plugin` narrows things down.

**Origin legend**
- **custom**: defined in this dotfiles repo
- **override**: custom binding that replaces a plugin or builtin default
- **plugin**: provided by a plugin or tool (name given)
- **builtin**: default of the tool itself, listed only when commonly used

**Hiding a section:** add `<!-- disabled -->` to the end of its `##` heading. It stays in this file but is left out of the popup. Remove the marker to show it again.

`Prefix` = `Ctrl-b` (tmux default). `Hyper` = Caps Lock (Cmd+Ctrl+Opt+Shift).

---

## System-wide  `config/karabiner/karabiner.json`

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Caps Lock | Becomes Hyper (Cmd+Ctrl+Opt+Shift) | karabiner | custom |
| Hyper-t | Open/focus Alacritty | karabiner | custom |
| Hyper-b | Open/focus Google Chrome | karabiner | custom |
| Hyper-s | Open/focus Slack | karabiner | custom |
| Hyper-o | Open/focus Obsidian | karabiner | custom |
| Hyper-i | Open/focus IntelliJ IDEA | karabiner | custom |

## Terminal emulator: Alacritty  `config/alacritty/alacritty.toml`

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Ctrl-Shift-L | Hint mode: pick a URL (http/https/ssh/git/mailto/file/www) and `open` it | alacritty | custom |
| Ctrl-Shift-O | Hint mode: pick a ticket ID (HDFS-123, SO-1, #12 ...) and send it to `bin/router` | alacritty | custom |
| Click on URL / ticket ID | Open it directly, no modifier needed (same hints as above) | alacritty | custom |
| Option key | Acts as Alt/Meta in the terminal (`option_as_alt = Both`) | alacritty | custom |
| Select text | Selection is copied to the clipboard automatically | alacritty | custom |

## Terminal emulator: Kitty  `config/kitty/kitty.conf` <!-- disabled --> 

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Ctrl-h | Next kitty window | kitty | custom |
| Ctrl-j | Previous kitty window | kitty | custom |
| F1 | New kitty window in the current directory | kitty | custom |
| Select text | Copied on select | kitty | custom |

## tmux  `config/tmux/tmux.conf`  (Prefix = Ctrl-b)

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Prefix \ | Split pane horizontally (side by side) | tmux | custom |
| Prefix - | Split pane vertically (stacked) | tmux | custom |
| Prefix r | Reload tmux config | tmux | custom |
| Prefix h / j / k | Select pane left / down / up; passes through to Neovim | tmux | custom |
| Prefix Ctrl-h / j / k / l | Resize pane by 5 cells (repeatable) | tmux | custom |
| Prefix m | Zoom/unzoom current pane (repeatable) | tmux | custom |
| Prefix / | Open this cheatsheet in a popup | tmux | custom |
| Prefix a | Open Luffy in a popup; reattaches to the running chat if there is one | tmux + luffy | custom |
| Luffy popup: Esc | Hide the popup but keep Luffy running in the background (`/quit` or Ctrl-d really ends it) | tmux + luffy | custom |
| Prefix l | Launcher: fuzzy-pick a saved command and run it in the current pane | launcher | custom |
| Prefix g | lazygit in a 90% rounded popup, in the pane's directory | tmux | custom |
| Prefix t | sesh session/project picker (fzf-tmux popup) | tmux + sesh | custom |
| Prefix f | tmux-fingers: hint-copy tokens on screen (also matches `HDFS-123` / `HDDS-123`) | tmux-fingers | plugin |
| Prefix y | Copy current command line to the clipboard | tmux-yank | plugin |
| Prefix Y | Copy current pane's working directory to the clipboard | tmux-yank | plugin |
| Copy mode: y | Yank selection to the system clipboard | tmux-yank | plugin |
| Copy mode: o | Open selection with the system opener | tmux-open | plugin |
| Copy mode: Ctrl-o | Open selection in `$EDITOR` | tmux-open | plugin |
| Copy mode: Shift-s | Search selection on the web | tmux-open | plugin |
| Prefix I | Install plugins (TPM) | tpm | plugin |
| Prefix U | Update plugins (TPM) | tpm | plugin |
| Prefix Alt-u | Remove plugins not in the config (TPM) | tpm | plugin |
| Prefix Ctrl-p / Ctrl-n | Previous / next window (repeatable) | tmux-sensible | plugin |
| Mouse | Click panes/windows, drag borders, scroll (`mouse on`) | tmux | custom |
| Prefix [ | Enter copy mode (vi keys, `mode-keys vi`) | tmux | builtin |
| Copy mode: v | Begin selection | tmux | custom |
| Copy mode: Ctrl-v | Begin rectangle (block) selection | tmux | custom |
| Prefix c | New window | tmux | builtin |
| Prefix n / p | Next / previous window | tmux | builtin |
| Prefix 1..9 | Jump to window (numbering starts at 1) | tmux | builtin |
| Prefix , | Rename window | tmux | builtin |
| Prefix & | Kill window | tmux | builtin |
| Prefix x | Kill pane | tmux | builtin |
| Prefix d | Detach from session | tmux | builtin |
| Prefix s | Interactive session/window tree | tmux | builtin |
| Prefix $ | Rename session | tmux | builtin |
| Prefix ? | List all tmux key bindings | tmux | builtin |

## Zsh line editing  `config/zsh/zshrc`  (emacs mode, `bindkey -e`)

| Keys | Action | Tool | Origin |
|---|---|---|---|
| ? (empty prompt) | Open this cheatsheet | zsh widget | custom |
| Ctrl-f | `zi`: interactive zoxide directory jump | zsh + zoxide | override (replaces forward-char) |
| Ctrl-t | `sec`: sesh session picker | zsh + sesh | override (replaces fzf file picker) |
| Ctrl-e | Edit the current command in `$EDITOR` (nvim) | zsh | override (replaces end-of-line) |
| Ctrl-u | Kill from cursor to start of line | zsh | override (replaces kill-whole-line) |
| Ctrl-Space | Move forward one word (also accepts one word of an autosuggestion) | zsh | custom |
| Alt-r | Interactive find/replace on the current command line | zsh widget | custom |
| Alt-Enter | Ask Luffy what you typed instead of running it (nothing is echoed; `lask '...'` is saved in history so Up + Enter re-asks). Spinner for up to 30s; if answered it prints. Enter or Ctrl-C (or the 30s running out) gives the prompt back while Luffy keeps working, and a notice appears when it is ready | zsh widget + luffy | custom |
| Ctrl-x a | Turn a plain-English sentence into a shell command for you to review. | zsh widget + luffy | custom |
| Alt-a | View the latest Luffy answer (tmux popup or pager; q closes) | zsh widget + luffy | override (replaces accept-and-hold) |
| Up / Down | History search matching the text already typed | zsh | override (replaces atuin's Up binding) |
| Space | Expand history references (`!!`, `!$`) as you type | zsh | custom |
| Ctrl-r | Fuzzy search shell history | atuin | plugin |
| Alt-c | fzf: cd into a directory (uses `fd`) | fzf | plugin |
| Tab | fzf-powered completion menu | fzf-tab | plugin |
| Right arrow / End | Accept the grey autosuggestion | zsh-autosuggestions | plugin |
| Esc then q | Shelve the current command; it reappears after the next command | zsh | builtin |
| Alt-. | Insert last argument of previous command; repeat to walk back | zsh | builtin |
| Ctrl-a | Beginning of line | zsh | builtin |
| Alt-b / Alt-f | Move back / forward one word | zsh | builtin |
| Ctrl-x r | Replace one argument of the current command | zsh | custom |
| Alt-t | swap shell words, using shell-aware boundaries | zsh | builtin |
| Ctrl-w | Delete previous word | zsh | builtin |
| Ctrl-k | Delete to end of line | zsh | builtin |
| Ctrl-y | Paste back the last killed text | zsh | builtin |
| Ctrl-_ | Undo line edit | zsh | builtin |
| Ctrl-l | Clear the screen | zsh | builtin |

## Zsh aliases  `config/zsh/alias`

| Alias | Expands to | Tool | Origin |
|---|---|---|---|
| reload! | Re-source `~/.zshrc` | zsh | custom |
| dotup | Pull dotfiles and re-run `install.sh` | dotfiles | custom |
| ji | `bin/jira` | dotfiles | custom |
| pd | `bin/pagerduty` | dotfiles | custom |
| rl | `bin/rootly` | dotfiles | custom |
| gl | `bin/git-log` | dotfiles | custom |
| g | `git` | git | custom |
| gbc | Copy current git branch name to the clipboard | git | custom |
| vi | `nvim` | neovim | custom |
| sec | Pick a sesh session with fzf and connect | sesh | custom |
| ls / ll / la / tree | `lsd`, `lsd -lh`, `lsd -a`, `lsd --tree` | lsd | custom |
| goto | `z` (zoxide) | zoxide | custom |
| lk | `walk --icons` file browser | walk | custom |
| mdcat | `mdcat --theme solarized-dark` | mdcat | custom |
| bat / fd | Mapped to `batcat` / `fdfind` on Debian/Ubuntu | bat, fd | custom |
| c | Pipe to the system clipboard (`pbcopy`/`xclip`/`xsel`) | clipboard | custom |
| cgrep | `grep --color` | grep | custom |
| path | Print each `$PATH` entry on its own line | zsh | custom |
| xls | `tmux ls` | tmux | custom |
| xa | `tmux attach -t` | tmux | custom |
| xd | `tmux detach` | tmux | custom |
| today | Open tasks tagged `#today` in the vault, rendered with mdcat | `bin/todo` | custom |
| review | Open tasks tagged `#review` | `bin/todo` | custom |
| inprogress | Tasks marked in progress `[/]` | `bin/todo` | custom |
| todo | All open tasks from Daily Notes | `bin/todo` | custom |

## Zsh functions  `config/zsh/functions`

| Command | Action | Tool | Origin |
|---|---|---|---|
| e [query] | fzf file picker with bat preview, opens the result in `$EDITOR` | zsh + fzf + fd + bat | custom |
| r old new | Re-run the previous command with `old` replaced by `new` | zsh | custom |
| rtmux host [session] | SSH via autossh and attach to (or create) a remote tmux session | zsh + autossh | custom |
| z / zi | Jump to a frecent directory / pick one interactively | zoxide | plugin |
| (directory name) | `autocd`: typing a directory name cds into it | zsh | custom |

## Git  `config/git/gitconfig`  (use as `git <alias>` or `g <alias>`)

| Alias | Action | Tool | Origin |
|---|---|---|---|
| git s | Short status | git | custom |
| git lg | Pretty log, last 30 commits | git | custom |
| git br | Branches sorted by recent commit, with subject and author | git | custom |
| git sh | `git show` using the external diff (difftastic) | git | custom |
| git cob name | Create and check out a new branch | git | custom |
| git cm | Check out `master` | git | custom |
| git del branch | Force-delete a branch (`branch -D`) | git | custom |
| git fu | Fetch `upstream` | git | custom |
| git mum | Merge `upstream/master` | git | custom |
| git pom | Push to `origin master` | git | custom |
| git a | List all git aliases | git | custom |
| git diff | Uses `difft` (difftastic) as the diff tool | difftastic | custom |

## CLI helpers  `.dotfiles/bin/`

| Command | Action | Tool | Origin |
|---|---|---|---|
| jira / ji | Jira CLI | jira | custom |
| pagerduty / pd | PagerDuty CLI | pagerduty | custom |
| rootly / rl | Rootly CLI | rootly | custom |
| git-log / gl | Custom git log viewer | git-log | custom |
| router | Resolve a ticket/ID to a URL and open it (used by Alacritty Ctrl-Shift-O) | router | custom |
| launcher | fzf command picker behind tmux Prefix l | `launcher` | custom |
| todo | Task lists from the Obsidian vault | todo | custom |
| lask question | Same as Alt-Enter, typed by hand: `lask why is my disk full` | zsh + luffy | custom |
| lview [file] | View the latest (or a given) Luffy answer | zsh + luffy | custom |
| luffy-questions [-a] | List questions still being answered, or answered but not viewed yet (-a: all) | zsh + luffy | custom |
| luffy-answers | fzf picker over every saved Luffy answer (rendered preview); answers live in `~/.local/share/luffy/answers/` | zsh + luffy | custom |
| luffy | Local AI assistant: interactive chat, or `luffy -p "question"` for one answer. Piped stdin becomes context (e.g. git diff into luffy -p "commit message"). Flags: `--plain`, `--no-stdin` | luffy | custom |


## Neovim  `config/nvim/lua/config/keymaps.lua`  (LazyVim)

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Ctrl-b h / j / k / l | Move between Neovim splits; at the edge, hand off to the tmux pane | neovim + tmux | custom |
| Space | Leader key (shows which-key menu) | LazyVim | plugin |
| Space Space | Find files | LazyVim | plugin |
| Space / | Grep in project | LazyVim | plugin |
| Space e | File explorer | LazyVim | plugin |
| Space , | Switch buffer | LazyVim | plugin |


## Known overlaps and gotchas

- **Ctrl-t, Ctrl-f, Ctrl-e, Ctrl-u** are rebound after fzf/zsh load, so fzf's file picker, `forward-char`, `end-of-line` and `kill-whole-line` are shadowed.
- **Up/Down** are bound after `atuin init`, so atuin's Up-arrow popup is replaced by prefix history search. Ctrl-r still opens atuin.
- `git cm`, `mum`, `pom` assume a `master` default branch, while `init.defaultBranch` is `main`.
