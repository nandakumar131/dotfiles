# Shortcuts Cheatsheet

Opened with `?` on an empty prompt or `Prefix /`. Type to search, e.g. `tmux custom` or `zsh plugin`.

`Prefix` = `Ctrl-b`. `Hyper` = Caps Lock (Cmd+Ctrl+Opt+Shift). Origin: **custom** (this repo), **override** (replaces a default), **plugin**, **builtin**.
To hide a section, add `<!-- disabled -->` to its `##` heading.

---

## Alacritty  `config/alacritty/alacritty.toml`

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Ctrl-Shift-L | Hint mode: pick a URL to open | alacritty | custom |
| Ctrl-Shift-O | Hint mode: pick a ticket ID to open | alacritty | custom |

## Terminal emulator: Kitty  `config/kitty/kitty.conf` <!-- disabled -->

| Keys | Action | Tool | Origin |
|---|---|---|---|
| F1 | New window in the current directory | kitty | custom |

## tmux  `config/tmux/tmux.conf`

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Prefix \ / - | Split side by side / stacked | tmux | custom |
| Prefix h / j / k / l | Select pane (passes through to Neovim) | tmux | custom |
| Prefix H / J / K / L | Resize pane (repeatable) | tmux | custom |
| Prefix r | Reload config | tmux | custom |
| Prefix / | Cheatsheet popup | tmux | custom |
| Prefix Space | Launcher: pick a saved command and run it | launcher | custom |
| Prefix g | lazygit popup | tmux | custom |
| Prefix t | sesh session picker | tmux + sesh | custom |
| Prefix y | Copy current command line | tmux-yank | plugin |
| Prefix [ | Copy mode (vi keys) | tmux | builtin |
| Copy mode: v / Ctrl-v | Begin selection / rectangle selection | tmux | custom |
| Copy mode: y | Yank selection to the clipboard | tmux-yank | plugin |
| Prefix c | New window | tmux | builtin |
| Prefix n / p | Next / previous window | tmux | builtin |
| Prefix 1..9 | Jump to window | tmux | builtin |
| Prefix , / $ | Rename window / session | tmux | builtin |
| Prefix z | Zoom/unzoom pane | tmux | builtin |
| Prefix x / & | Kill pane / window | tmux | builtin |
| Prefix s | Session/window tree | tmux | builtin |
| Prefix d | Detach | tmux | builtin |
| Prefix ? | List all tmux bindings | tmux | builtin |

## Rex  `config/rex/init.lua`

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Prefix Ctrl-b | Send a literal Ctrl-b | rex | custom |
| Prefix \ / - | Split side by side / stacked | rex | custom |
| Prefix h / j / k / l | Focus pane (no Neovim passthrough: use Ctrl-w in Neovim) | rex | custom |
| Prefix H / J / K / L | Resize pane by 5 | rex | custom |
| Prefix R | Resize mode: h / j / k / l resize, `=` balance, Esc / Enter exit | rex | custom |
| Prefix g | lazygit popup | rex | custom |
| Cmd-O | Activity popup | rex | custom |
| Prefix t | Project picker: Enter opens in Rex, Alt-Enter also opens in Zed (local) | rex + rex-project | custom |
| Prefix / | Cheatsheet popup | rex | custom |
| Prefix Space | Launcher: pick a saved command and run it | launcher | custom |
| Prefix ? | Show the keys that can follow the prefix | rex | custom |
| Ctrl-Shift-O | Hint mode: label URLs, tickets, incidents, PRs; type a label to open, capitals to copy | rex-hint | custom |
| Prefix c | New window (tab) | rex | custom |
| Prefix n / p | Next / previous window | rex | custom |
| Prefix 1..9 | Jump to window | rex | custom |
| Prefix , / $ | Rename window / session | rex | custom |
| Prefix z | Zoom/unzoom pane | rex | custom |
| Prefix x / & | Kill pane / window | rex | custom |
| Prefix s | Session switcher | rex | custom |
| Prefix [ | Copy mode (vi keys) | rex | custom |

## Zsh line editing  `config/zsh/zshrc`

| Keys | Action | Tool | Origin |
|---|---|---|---|
| ? (empty prompt) | Open this cheatsheet | zsh | custom |
| Ctrl-r | Fuzzy history search | atuin | plugin |
| Up / Down | History search by typed prefix | zsh | override |
| Ctrl-t | Pick files, paste paths | fzf | plugin |
| Alt-c | cd into a directory | fzf | plugin |
| Tab | Completion menu | fzf-tab | plugin |
| Right arrow / End | Accept autosuggestion | zsh-autosuggestions | plugin |
| Ctrl-Space | Forward one word | zsh | custom |
| Ctrl-x Ctrl-e | Edit command in `$EDITOR` | zsh | custom |
| Ctrl-u | Kill to start of line | zsh | override |
| Alt-r | Find/replace in the command line | zsh | custom |
| Alt-Enter | Ask Luffy what you typed; start with `/think ` to reason first; while it works Enter = background, Ctrl-C = cancel (empty line after a failure: why it failed) | zsh + luffy | custom |
| Alt-a | View latest Luffy answer | zsh + luffy | override |
| Space | Expand `!!`, `!$` as you type | zsh | custom |
| Esc then q | Shelve command, restored after the next one | zsh | builtin |
| Alt-. | Last argument of previous command | zsh | builtin |
| Alt-b / Alt-f | Back / forward one word | zsh | builtin |
| Ctrl-a | Start of line | zsh | builtin |
| Ctrl-w / Ctrl-k | Delete previous word / to end of line | zsh | builtin |
| Ctrl-y | Paste last deleted text | zsh | builtin |
| Ctrl-_ | Undo | zsh | builtin |
| Ctrl-l | Clear screen | zsh | builtin |

## Zsh aliases and functions  `config/zsh/alias`, `config/zsh/functions`

| Command | Action | Tool | Origin |
|---|---|---|---|
| reload! | Re-source `~/.zshrc` | zsh | custom |
| dotup | Pull dotfiles and re-run `install.sh` | dotfiles | custom |
| g | `git` | git | custom |
| gbc | Copy current branch name | git | custom |
| vi | `nvim` | neovim | custom |
| ls / ll / la / tree | `lsd` variants | lsd | custom |
| lk | `walk` file browser | walk | custom |
| sec | Pick a sesh session | sesh | custom |
| c | Pipe to the clipboard | clipboard | custom |
| cgrep | `grep --color` | grep | custom |
| path | Print `$PATH`, one per line | zsh | custom |
| xls / xa / xd | `tmux ls` / `attach -t` / `detach` | tmux | custom |
| today / review / inprogress / todo | Vault task lists, rendered with mdcat | `bin/todo` | custom |
| rtmux host [session] | SSH (autossh) into a remote tmux session | autossh | custom |
| z / zi | Jump to a frecent directory / pick one | zoxide | plugin |

## Git  `config/git/gitconfig`  (`git <alias>` or `g <alias>`)

| Alias | Action | Tool | Origin |
|---|---|---|---|
| git s | Short status | git | custom |
| git lg | Pretty log, last 30 | git | custom |
| git br | Branches by recent commit | git | custom |
| git sh | `show` with difftastic | git | custom |
| git cob name | Create and check out a branch | git | custom |
| git del branch | Force-delete a branch | git | custom |
| git fu | Fetch `upstream` | git | custom |
| git a | List git aliases | git | custom |

## CLI helpers  `bin/`

| Command | Action | Tool | Origin |
|---|---|---|---|
| jira / pagerduty / rootly | Service CLIs | bin | custom |
| git-log | Custom git log viewer | git-log | custom |
| todo | Task lists from the Obsidian vault | todo | custom |
| lookout | Daily dashboard: tasks, on-call, alerts, Jiras + Luffy's note (`--no-note` skips it) | luffy | custom |
| oncall-board | On-call only: who is on call, your upcoming shifts, high-severity Rootly alerts, all follow-ups with Slack/mail links (`--open N` opens one) | luffy | custom |
| repo-brief | This repo at a glance: branch, changes, commits, PRs, todos (`--note` adds Luffy's) | luffy | custom |
| lcommit | Luffy drafts a commit message for staged changes; your editor confirms | luffy | custom |
| lreview | Luffy reviews uncommitted changes, thinking on (`--staged`, or `lreview main` for the branch) | luffy | custom |
| router | Open a ticket/ID as a URL | router | custom |
| launcher | Command picker behind `Prefix Space` | launcher | custom |
| luffy | Local AI assistant: chat, or `luffy -p "question"` (stdin becomes context) | luffy | custom |
| luffy --doctor | Check install, config, Ollama, models, tools and notes; exit 1 on failures | luffy | custom |
| atuin-history | Search shell history: `--query --cwd --after --failed` (also Luffy's shell_history tool) | atuin | custom |
| lask / lview / lreset | Ask, view latest answer, clear this session's context | luffy | custom |
| luffy-answers | Browse saved answers: `--all` every session, `--search WORDS` look inside them | luffy | custom |

## Neovim  `config/nvim/lua/config/keymaps.lua`  (LazyVim)

| Keys | Action | Tool | Origin |
|---|---|---|---|
| Ctrl-b h / j / k / l | Move between splits, hand off to tmux at the edge | neovim + tmux | custom |
| Space Space | Find files | LazyVim | plugin |
| Space / | Grep in project | LazyVim | plugin |
| Space e | File explorer | LazyVim | plugin |
| Space , | Switch buffer | LazyVim | plugin |

## Gotchas

- **Ctrl-u** kills to the start of the line (bash-style), not the whole line.
- **Up/Down** override atuin's Up-arrow popup; Ctrl-r still opens atuin.
