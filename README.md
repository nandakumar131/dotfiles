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
| `config/luffy/luffy.toml` | `~/.config/luffy/luffy.toml` (only if `luffy` is installed) |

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
`PATH` by `zshrc`: `jira`, `pagerduty`, `rootly`,
`git-log`, `lookout` (a dashboard of your tasks, on-call, alerts and Jiras with a short note from Luffy; `--no-note` skips the note; also in the launcher), `todo` (`today`/`review`/`inprogress`/`todo` aliases),
`router` (opens ticket IDs from Alacritty), `launcher`, and `luffy`.

`bin/launcher` is a global command launcher: `config/launcher/commands`
(read directly from `~/.dotfiles`, not symlinked) lists `alias|command`
pairs, and `prefix+Space` (tmux) fuzzy-picks one by alias and runs the resolved
command in the current pane. (`prefix+g` in tmux opens lazygit.)

## Luffy (local AI assistant)

Luffy lives in its own repo (`nandakumar131/luffy`) and the dotfiles work without it: when `luffy`
isn't on `PATH`, none of its shell hooks, widgets or key bindings are loaded, and the launcher and
cheatsheet hide the entries that need it. `./install.sh` installs it by running Luffy's public
installer (`curl -fsSL https://raw.githubusercontent.com/nandakumar131/luffy/main/install.sh | bash`),
which sets up a private virtualenv and links `luffy` into `~/.local/bin` on macOS and Linux
(Python 3.11+). Open a new shell (or run `reload!`) afterwards to load the integration.
`./doctor.sh` reports whether it is installed.

To work on Luffy itself, clone its repo, change the code and run its `./install.sh` from the clone
(editable install). See the Luffy README for updating.

**Config:** my Luffy config lives here, in `config/luffy/luffy.toml` (models, the tools that wrap
`bin/todo`, `bin/jira`, `bin/rootly` and `bin/atuin-history`, the notes folder), and `./install.sh` links it
to `~/.config/luffy/luffy.toml` once `luffy` is installed. Luffy's own repo only ships a generic default
(`config/luffy.toml` there), which its installer copies into place when no config exists yet; on a fresh
machine the link step then backs that copy up as `luffy.toml.backup-<time>` and replaces it with the link.
Luffy reads the config on every run, so edits here apply to the next command. Machine-specific values
(for example the notes folder in `[notes] paths`) are plain edits to this file.

**Ask without leaving the prompt:** type a question and press `Alt-Enter` (Option-Enter)
instead of Enter. Plain Enter still runs your line as a shell command. Your question stays on the
prompt line as you typed it but is never executed (no `lask ...` line): the ask runs just before the
next prompt, so the prompt you were at stays on screen above the output. The question is the first line of the answer, and
`lask '<question>'` is saved in history so Up + Enter re-asks. A spinner showing a short version
of the question runs until Luffy answers, then the answer is printed; there is no time limit.
Start the line with `/think ` (`/think why does this deadlock?`) to have the model reason before it
answers: slower (a hard question can take about 2.5 times as long) but often better. The spinner shows a
🧠 while it thinks. `lask --think '...'`, `LUFFY_THINK=1` and `luffy --think` do the same, and `/think` toggles
it inside the interactive `luffy` chat. `lreview` thinks by default (`LUFFY_THINK=0 lreview` to skip it).
While it waits, `Enter` sends the request to the background (you get the prompt back, and a notice
plus a tmux status message appears when it is done) and `Ctrl-C` cancels the request. Text you type
meanwhile is kept for the next prompt.
`Alt-a` shows the latest answer (a tmux
popup, or a pager outside tmux), `lview` does the same by hand, and `luffy-answers` browses
them with fzf: this session's by default, `--all` for every session (including answers saved before
sessions existed), and `--search WORDS` to keep only the answers whose question or text contains every
word, in any case (`luffy-answers -a -s raft`; each hit shows the matching line). Answers are saved as
Markdown in `~/.local/share/luffy/answers/<session>/` (per terminal session, so `Alt-a` only shows this session's); a file
only appears once the answer is complete. Ollama serves one request at a time with this model,
so overlapping questions queue.

**Terminal awareness:** before every prompt `lib/luffy.sh` writes a small state file
(`~/.cache/luffy/context.<session>.<pane>`: directory, last command, exit status, duration, tmux pane), and Luffy adds
git state and the pane's recent output when it answers, so `Alt-Enter` on an empty line after a
failed command asks "why did that fail?" with nothing to copy. A failed command also prints a faint
`↳ exit N · Alt-Enter asks Luffy why` line (not for Ctrl-C, `grep`/`diff`/`test` and similar).
A mistyped command gets `did you mean: ...` (fuzzy match, no model) or an install hint from the model
(waits at most 3 seconds), and a "command" that is clearly a question (`how do I undo a commit`)
is asked to Luffy instead of printing "command not found". Switches: `LUFFY_HINT=0`,
`LUFFY_SUGGEST=0`, `LUFFY_NOT_FOUND_ASK=0`, `LUFFY_WARMUP=fast|all|off`. Models are kept loaded for
30 minutes (`keep_alive`), and a new shell preloads `models.fast` (`qwen3:4b-instruct` here; a small model
makes the install hints instant).

**One assistant per terminal session:** `Alt-Enter` is the way to talk to Luffy, and it remembers
the conversation, so a follow-up works (`what is raft`, then `how is it different from paxos`).
The memory is tied to the tmux session (the tty outside tmux) and kept on disk, so it is shared by
every pane of that session and survives restarts; it expires after 2 hours idle, and `lreset`
clears it by hand (the conversation and this pane's terminal snapshot; saved answers stay).
`luffy --context` shows what Luffy currently holds for this pane and session, including how much of the context window the last ask used (measured by Ollama) and totals for the session. What the terminal looks like (last command, status, pane output) is kept per
pane, so "why did that fail?" is about the pane you are in. Typing `luffy` in a pane gives an
interactive chat that continues the same conversation.

**Ask about the code you are in:** `cd` into a project and `Alt-Enter` a question about it
("how does the retry logic work?"). Luffy lists, searches and reads files in the project (the git
root of the pane's directory) and answers with `path:line` references. It is read-only, skips
secrets and ignored files, and takes a few minutes on the 27B model; you get your prompt back and a
notice meanwhile. Details in the Luffy README ("Codebase tools").

**Git helpers and the repo brief:** `lcommit` has Luffy read your staged diff and the repo's recent
commit subjects, then drafts a message in the same style and opens it in your editor (`git commit -e`),
so nothing is committed until you save; `lcommit --print` only prints it. `lreview` reviews your
uncommitted changes (`--staged`, or `lreview main` for this branch against `main`) and lists real
problems with `file:line` and a fix, with thinking on. `repo-brief` is a `lookout`-style dashboard of the repository you
are in (branch and upstream, staged/modified/untracked counts, recent commits, branches, your open
pull requests through `gh`, and todos that mention the repo's name); `repo-brief --note` adds a
two-sentence "where you left off" from Luffy. All three are in the launcher. They share the drawing
code in `lib/dash.py` with `lookout` and the spinner in `lib/ask.sh`.

**Manuals, notes and todos:** Luffy can read the manual pages on this machine (`read_manual`: "which
tar flag extracts into another directory?"), and, when you ask it to, save a note or add a todo.
Those writes go only to a flat `luffy/` folder inside your vault (`~/vault/luffy/`), append-only.
Quick notes go to `Notes.md` and tasks to `Todo.md`; Luffy lists the folder first (`list_notes`) and
appends to a topic file such as `Raft.md` when a note belongs to one, or starts a new one when you ask for
a named file ("put it in a Kafka file"). Todos are written as `- [ ] text #today ⏫`, so `todo today` and `lookout`
pick them up. See the Luffy README for the details and for turning either off.

**Live progress and the prompt indicator:** while an `Alt-Enter` ask runs, the spinner shows
what Luffy is doing ("reading cli.py", "git diff", "searching your notes") instead of a generic
phrase (Luffy writes the current step to `$LUFFY_STATUS_FILE`). When an ask is sent to the
background, the starship prompt shows `luffy ⏳` while it works and `luffy ✔` once an answer is
waiting, until you view it with `Alt-a`. The indicator is starship's `env_var` module reading
`LUFFY_STATE`, which only `lib/luffy.sh` sets, so it appears only where Luffy is installed and
renders nothing otherwise (in `config/starship/starship.toml` and `starship_simple.toml`).

**Shell history:** `bin/atuin-history` searches your atuin history read-only (one line per command:
time, exit code, directory, command; multi-line commands joined, passwords/tokens masked). Luffy's
`shell_history` tool wraps it, so you can ask "what was that docker command from last week?" or
"which commands failed today?". Run `luffy --doctor` to check the installation, config, Ollama,
models, tools and notes folders in one go.

**Prompt colours:** zsh-syntax-highlighting would paint a question like `what is raft` as an
error. A small extra highlighter tints lines that look like questions (they start with
what/why/how/... or have 4+ words and are not a command), while typos such as `gti status`
stay red. Implemented in `lib/luffy.sh`.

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

## Rex task worktrees

In Rex, **Ctrl-b t** lists saved projects and their local Git worktrees. Use
**Enter** to open Rex only or **Alt-Enter** to open Rex and the same folder in Zed.
Remote projects still open in Rex only. For repeatable launches, use
`rex-project NAME` or `rex-project --zed NAME` (for example, `luffy--feature`).

The picker uses the Rex palette, indented task rows, and **LOCAL** / **SSH**
badges. Its details pane shows the project, host, layout, and checkout path;
it sits beside the list in wide popups and below it in narrower ones. Press
**Ctrl-/** to toggle details or **Esc** to cancel.

For a remote Git project, select its **Tasks…** entry (for example,
**devpod / Tasks… @devpod**). This opens a second picker with worktrees on
that host and **+ New task…**. Remote discovery only runs when you open this
submenu, so an offline devpod does not slow down the local project picker.
Git commands run over SSH using the project's host entry from `rex hosts`;
the host needs an `ssh://` endpoint, Bash, Git, and working non-interactive SSH
authentication. The helper is streamed over SSH; dotfiles need not be installed
on the devpod. SSH uses your normal configuration, including proxy settings.

Remote tasks use the same `task/<name>` branches and sibling worktree layout,
but the checkout and both task shells live on the devpod. Reopen a remote task
from the submenu or directly with `rex-project devpod--feature`. Existing
branches are never reset, and untracked configuration is not copied. Alt-Enter
and `--zed` remain local-editor actions and do not open remote paths in local Zed.

Select **+ New task…** under a local Git project, then enter a name such as
`feature` and confirm the Git base shown. The launcher checks out
`task/feature` in a sibling folder such as
`~/Codebase/luffy.worktrees/feature` without changing the main checkout.
It opens a task session with two shells in that folder; it does not start an
agent or copy untracked configuration. Reopening the task resumes the existing
Rex session. An existing task branch is reused, never reset.

When you're done, close the task's Rex session and Zed workspace before removing
its worktree with `git worktree remove PATH` from the project. Git refuses normal
removal if the worktree has local changes; removing it does not delete the branch.
For remote tasks, run the removal command on the devpod, not on your Mac.

## Zed manual code review

`config/zed/settings.json` and `config/zed/keymap.json` are linked into
`~/.config/zed/` when Zed is installed. Edit the repo copies to keep changes in
Git. Run `./relink.sh` to set up the links after cloning or installing Zed.

- **Ctrl-Option-B**: choose a base branch to review the task against.
- **Ctrl-Option-D**: view working changes relative to `HEAD`.
- **`]c` / `[c`** in Vim normal mode: jump to the next or previous diff hunk.

Diffs use side-by-side panes when there is room and fall back to unified diffs
in narrower windows. The settings also preserve the Java language server’s
SDKMAN JDK pin; if a machine uses a different JDK, adjust `java_home` there.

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
| `~/.config/zsh/env.local`                 | `zshrc`, `bin/lookout` | plain `export` lines, e.g. `CUSTOM_SCRIPTS` (a directory of private scripts; `followups` there feeds Lookout and Luffy) |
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
