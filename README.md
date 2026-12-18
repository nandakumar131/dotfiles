# dotfiles

Personal dotfiles for macOS and Linux. Symlinked into place; packages installed via
[Homebrew](https://brew.sh) on macOS or the native package manager on Linux.

## Setup

**Brand new machine/container** (no clone needed):

```sh
curl -fsSL https://raw.githubusercontent.com/nandakumar131/dotfiles/main/bootstrap.sh | bash
```

This clones the repo to `~/.dotfiles` and runs `install.sh`.

**Already cloned:**

```sh
~/.dotfiles/install.sh
```

`install.sh` is safe to re-run any time (e.g. after `git pull`, or to pick up
config files added later) - it installs packages (via Homebrew on macOS, or the
native package manager on Linux - see below), then symlinks every config into
place. Anything already at a destination path gets backed up
(`<file>.backup-<timestamp>`) before being replaced.

Update the alias `dotup` does exactly this: `git pull && ./install.sh`.

## Cross-platform package installation

`packages/packages.list` is a single, package-manager-agnostic manifest (one row per
tool, with a column per manager). `install.sh` detects the platform and picks the
right column: Homebrew on macOS, otherwise the first of `apt`/`dnf`/`pacman` found on
`PATH` (`zypper`/`apk` are detected but don't have verified package-name mappings yet -
anything landing there is reported as "install manually"). A tool already on `PATH` -
however it got there - is never reinstalled, and a manifest row with no known package
for the detected manager just prints a one-line "install manually" notice instead of
guessing.

A handful of tools (`starship`, `atuin`, `yq` on distros where they're not in the
default repos; the `zsh-autosuggestions`/`zsh-syntax-highlighting`/`fzf-tab` zsh
plugins everywhere) are installed via their official curl script or a plain
`git clone` instead - see `packages/script.install`/`packages/git.install`, which use
the same "skip if the binary or destination directory already exists" logic.

GUI apps (Alacritty, iTerm2, Rectangle, Karabiner-Elements) are intentionally **not**
automated - install them by hand. Their config files are still symlinked automatically
once the app is present (see below).

## What's here

| Path                  | Linked to                    |
|------------------------|-------------------------------|
| `config/zsh/zshrc`     | `~/.zshrc`                    |
| `config/git/gitconfig` | `~/.gitconfig`                |
| `config/nvim/lua/...`  | `~/.config/nvim/lua/...` (options, keymaps, colorscheme; LazyVim itself is cloned) |
| `config/alacritty`     | `~/.config/alacritty`         |
| `config/kitty`         | `~/.config/kitty`             |
| `config/tmux/tmux.conf` | `~/.config/tmux/tmux.conf`   |
| `config/karabiner/karabiner.json` | `~/.config/karabiner/karabiner.json` |
| `config/starship/starship.toml` | `~/.config/starship.toml` |
| `config/lsd`           | `~/.config/lsd`               |
| `config/lazygit/config.yml` | `~/.config/lazygit/config.yml` |

Each config only gets symlinked if its tool is actually installed (`lib/link.sh`
checks a binary, or - for GUI apps with no CLI, like Karabiner-Elements - the
`/Applications` bundle), so `install.sh`/`doctor.sh` won't create e.g.
`~/.config/kitty` on a machine that doesn't have kitty. `zshrc` and `gitconfig`
always link, since every machine needs them.

`config/zsh/alias` and `config/zsh/functions` are sourced directly by
`zshrc`, not linked standalone. `zshrc` itself only sources/inits tools that
are actually installed (`fzf`, `starship`, `atuin`, `zoxide`, `direnv`,
`fzf-tab`, `zsh-autosuggestions`, `zsh-syntax-highlighting`), so it won't
error on a machine missing any of them; the last three fall back to a
`git clone` under `~/.config/zsh/plugins/` (see `packages/git.install`) on
distros with no native package for them.

`fd` backs `fzf`'s file/dir pickers (`Alt-C`, and the `e` function), respecting
`.gitignore`. (`Ctrl-T` is rebound to the `sesh` picker, see the cheatsheet.) `difftastic` is the default diff for `git diff`/`git log -p`/
`git show` (`diff.external = difft` in `config/git/gitconfig`) - structural,
syntax-aware diffs instead of line-based ones. `sesh` gives a `tmux`
project/session picker - `prefix+t` inside tmux, or `sec` / `Ctrl-T` in the shell. `gum`
and `tealdeer` (`tldr`) need no config beyond being on `PATH`; `install.sh`
seeds `tldr`'s cache.

`config/sketchybar/*` is macOS-only and not installed/linked automatically -
set up manually if you use it. `bin/` holds small personal helpers, put on
`PATH` by `zshrc`: `jira` (`ji`), `pagerduty` (`pd`), `rootly` (`rl`),
`git-log` (`gl`), `todo` (`today`/`review`/`inprogress`/`todo` aliases),
`router` (opens ticket IDs from Alacritty), `launcher`, and `luffy`.

`bin/launcher` is a global command launcher: `config/launcher/commands`
(read directly from `~/.dotfiles`, not symlinked) lists `alias|command`
pairs, and `prefix+l` (tmux) fuzzy-picks one by alias and runs the resolved
command in the current pane. (`prefix+g` in tmux opens lazygit; `prefix+l` replaces
the default "select pane right", use the arrow keys or the mouse for that.) `~/.config/launcher/commands.local` is read too if
present, for machine-local entries you don't want tracked.

## Luffy (local AI assistant)

`bin/luffy` runs the [Luffy](~/Codebase/luffy) assistant (Ollama-backed) from any
directory by calling its venv directly, so there is nothing to activate; set
`LUFFY_HOME` if the checkout lives elsewhere. `prefix+a` in tmux opens it in a popup.
**Ask without leaving the prompt:** type a question and press `Alt-Enter` (Option-Enter)
instead of Enter. Plain Enter still runs your line as a shell command. Your question stays on the
prompt line as you typed it but is never executed (no `lask ...` line): the ask runs just before the
next prompt, so the prompt you were at stays on screen above the output. The question is the first line of the answer, and
`lask '<question>'` is saved in history so Up + Enter re-asks. A spinner showing a short version
of the question runs for up to 30 seconds (`LUFFY_ASK_WAIT`, in tenths of a second): if Luffy
answers in time the answer is printed. `Enter` or `Ctrl-C` during the wait gives the prompt back
and Luffy keeps working (text you type meanwhile is kept for the next prompt); the same happens
after 30 seconds. Either way a notice (plus a tmux status message) appears when it is done.
`Alt-a` shows the latest answer (a tmux
popup, or a pager outside tmux), `lview` does the same by hand, and `luffy-answers` browses
all of them with fzf. `luffy-questions` lists what is still being answered or ready but not
viewed yet (`-a` includes viewed ones). Answers are saved as Markdown in `~/.local/share/luffy/answers/`; a file
only appears once the answer is complete. Ollama serves one request at a time with this model,
so overlapping questions queue.

**Sentence to command:** type what you want (`find files over 100MB`), press `Ctrl-x a`, and
the line is replaced by a command to review. It is never run for you, `Ctrl-_` restores your
sentence, and risky commands (`rm`, `sudo`, `dd`, pipes into a shell, ...) get a warning. This
uses `luffy --command`: no tools or notes, so it is much faster than a normal question.

**Prompt colours:** zsh-syntax-highlighting would paint a question like `what is raft` as an
error. A small extra highlighter tints lines that look like questions (they start with
what/why/how/... or have 4+ words and are not a command), while typos such as `gti status`
stay red. Implemented in `lib/luffy.sh`.

Luffy runs in its own background tmux server (`config/tmux/luffy.conf`, socket `luffy`):
`Esc` hides the popup but keeps the chat running, and `prefix+a` reattaches to the same
conversation. `/quit` or `Ctrl-d` inside Luffy ends it for real.

```sh
luffy                                   # interactive chat
luffy -p "what is on my todo today?"    # one answer, then exit
git diff | luffy -p "write a commit message for this"
luffy -p "summarize my jiras" --plain > summary.md
```

Piped stdin is attached as context (the last 30,000 characters are kept). When stdout
is not a terminal, or with `--plain`, output is raw Markdown with no spinner. Pass
`--no-stdin` from scripts or launchers whose stdin is open but empty, or luffy will
wait for EOF.

## Cheatsheet

`lib/docs/cheatsheet.md` lists every custom shortcut, alias and keybinding, with
the tool each belongs to and whether it is custom, an override of a default, or
from a plugin. Open it as a searchable popup with `?` on an empty prompt or
`prefix+/` in tmux (`lib/cheatsheet.sh`). Search is exact-match; separate words
with spaces to AND them (e.g. `tmux custom`). Enter/Esc just close it.

The markdown is the source of truth, so edit the tables there. To hide a section
from the popup without deleting it, add `<!-- disabled -->` to the end of its
`##` heading.

## Themes

Everything follows [Catppuccin Mocha](https://github.com/catppuccin): Alacritty
(`config/alacritty/catppuccin-mocha.toml`), tmux, fzf, bat, lazygit and lsd. Your
previous Alacritty palette is kept in `config/alacritty/my-custom-theme.toml` -
switch by changing the `import` list at the top of `alacritty.toml`.

- `bat` uses its built-in Catppuccin theme, selected with `BAT_THEME` in `zshrc`
  (needs bat 0.25+).
- `lazygit` reads `config/lazygit/config.yml`; `zshrc` sets `LG_CONFIG_FILE` and the
  tmux popup passes `--use-config-file`, because lazygit defaults to
  `~/Library/Application Support` on macOS.
- `lsd` themes permissions, sizes and dates; file/directory colours come from the
  terminal palette.

## Machine-local overrides

Not tracked by this repo, sourced/read automatically if present (`doctor.sh` reports
on all of these under "local overrides"):

| File                                     | Used by            | For                                                   |
|-------------------------------------------|--------------------|--------------------------------------------------------|
| `~/.config/zsh/alias.local`               | `zshrc`            | extra/overriding aliases                                |
| `~/.config/zsh/functions.local`           | `zshrc`            | extra/overriding functions                              |
| `~/.config/zsh/zshrc.local`               | `zshrc` (end)      | machine/work-specific env vars, tokens, PATH entries    |
| `~/.config/launcher/commands.local`       | `bin/launcher`     | machine-local launcher entries                          |
| `~/.config/git/gitconfig.local`           | `config/git/gitconfig` | machine/work-specific git config (`[include]`)      |
| `~/.config/starship/prompt.char.local`    | `config/starship/starship.toml` | custom prompt-char override            |
| `~/.config/jira/jira.yaml`                | `bin/jira`         | Jira connection settings and team member nicknames      |
| `~/.config/pagerduty/pagerduty.yaml`      | `bin/pagerduty`    | PagerDuty connection settings and team member nicknames |

Anything machine-specific or secret (API tokens, work-only SDK paths, etc.)
belongs in `~/.config/zsh/zshrc.local`, never in the tracked `zshrc`.

## Checking your setup

```sh
~/.dotfiles/doctor.sh
```

Read-only report of which symlinks are correct/stale/missing/skipped (tool not
installed), which expected CLI tools aren't on `PATH`, and which of the
machine-local override files above are present. Doesn't change anything -
re-run `install.sh` to fix what it finds. It also reports the GUI apps
(Alacritty, Karabiner-Elements), the Hack Nerd Font, that every theme file
Alacritty imports exists, and that bat can see its Catppuccin theme.

## Development

```sh
make check
```

Runs `zsh -n` on the zsh files, `bash -n` + `shellcheck` on the scripts, loads
`tmux.conf` on a throwaway tmux server, parses every TOML/JSON config, and checks
the cheatsheet renders with well-formed tables. Run it before committing.

Startup time: `ZSH_PROFILE=1 zsh -i -c exit` prints a `zprof` breakdown.
