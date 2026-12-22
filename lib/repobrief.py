"""repo-brief: where you are in this repository, at a glance.

Branch and upstream, what is staged, modified and untracked, recent commits,
your other branches, your open pull requests (through `gh`) and the todos that
mention this repository. All of it comes from git and your scripts; no model is
involved unless you ask for the note.

  repo-brief            the dashboard
  repo-brief --note     plus a two-sentence "where you left off" from Luffy
"""

from __future__ import annotations

import json
import os
import re
import shutil
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path

from rich.console import Console, Group
from rich.padding import Padding
from rich.style import Style
from rich.table import Table
from rich.text import Text

from dash import (  # noqa: E402  (lib/ is on sys.path when run as a script)
    PAL, Result, Task, ask_luffy, dim, gradient, metric, parse_tasks, pill, run,
    section, show_note, unavailable,
)

BIN = Path(os.environ.get("LOOKOUT_BIN_DIR") or Path(__file__).resolve().parent.parent / "bin")
MAX_WIDTH = 120
HAS_GH = shutil.which("gh") is not None


# --------------------------------------------------------------------------- data


@dataclass
class Tree:
    branch: str = ""
    upstream: str = ""
    ahead: int = 0
    behind: int = 0
    staged: list[tuple[str, str]] = field(default_factory=list)
    modified: list[tuple[str, str]] = field(default_factory=list)
    untracked: list[tuple[str, str]] = field(default_factory=list)
    conflicts: list[tuple[str, str]] = field(default_factory=list)

    @property
    def clean(self) -> bool:
        return not (self.staged or self.modified or self.untracked or self.conflicts)


def parse_status(out: str) -> Tree:
    tree = Tree()
    for line in out.splitlines():
        if line.startswith("# branch.head "):
            tree.branch = line[len("# branch.head "):]
        elif line.startswith("# branch.upstream "):
            tree.upstream = line[len("# branch.upstream "):]
        elif line.startswith("# branch.ab "):
            match = re.match(r"# branch\.ab \+(\d+) -(\d+)", line)
            if match:
                tree.ahead, tree.behind = int(match.group(1)), int(match.group(2))
        elif line.startswith("1 "):
            parts = line.split(" ", 8)
            xy, path = parts[1], parts[-1]
            if xy[0] != ".":
                tree.staged.append((xy[0], path))
            if xy[1] != ".":
                tree.modified.append((xy[1], path))
        elif line.startswith("2 "):
            parts = line.split(" ", 9)
            xy, path = parts[1], parts[-1].split("\t")[0]
            if xy[0] != ".":
                tree.staged.append((xy[0], path))
            if xy[1] != ".":
                tree.modified.append((xy[1], path))
        elif line.startswith("u "):
            tree.conflicts.append(("U", line.split(" ", 10)[-1]))
        elif line.startswith("? "):
            tree.untracked.append(("?", line[2:]))
    return tree


def short_age(text: str) -> str:
    """'2 hours ago' -> '2h'."""
    text = text.strip()
    match = re.match(r"(\d+)\s+(second|minute|hour|day|week|month|year)s?", text)
    if not match:
        return text.replace(" ago", "")
    return match.group(1) + {"second": "s", "minute": "m", "hour": "h", "day": "d", "week": "w", "month": "mo", "year": "y"}[match.group(2)]


def git(root: str, *args: str) -> Result:
    return run(["git", "-C", root, "--no-optional-locks", *args], timeout=15)


@dataclass
class Commit:
    sha: str
    subject: str
    author: str
    age: str


def parse_commits(out: str) -> list[Commit]:
    commits = []
    for line in out.splitlines():
        cols = line.split("\t")
        if len(cols) >= 4:
            commits.append(Commit(cols[0], cols[1], cols[2], short_age(cols[3])))
    return commits


@dataclass
class Branch:
    name: str
    age: str
    track: str
    current: bool


def parse_branches(out: str) -> list[Branch]:
    branches = []
    for line in out.splitlines():
        cols = line.split("\t")
        if len(cols) >= 4:
            branches.append(Branch(cols[0], short_age(cols[1]), cols[2].strip("[]"), cols[3].strip() == "*"))
    return branches


@dataclass
class PR:
    number: int
    title: str
    branch: str
    state: str  # DRAFT / APPROVED / CHANGES / REVIEW / OPEN
    author: str = ""


def parse_prs(result: Result) -> list[PR]:
    try:
        rows = json.loads(result.out or "[]")
    except json.JSONDecodeError:
        return []
    prs = []
    for row in rows:
        decision = (row.get("reviewDecision") or "").upper()
        state = "DRAFT" if row.get("isDraft") else {"APPROVED": "APPROVED", "CHANGES_REQUESTED": "CHANGES", "REVIEW_REQUIRED": "REVIEW"}.get(decision, "OPEN")
        author = (row.get("author") or {}).get("login", "")
        prs.append(PR(int(row.get("number", 0)), str(row.get("title", "")), str(row.get("headRefName", "")), state, author))
    return prs


# ------------------------------------------------------------------------ drawing

FILE_COLOR = {"M": "yellow", "A": "green", "D": "red", "R": "mauve", "C": "teal", "T": "peach", "?": "sky", "U": "red"}


def tilde(path: str) -> str:
    home = str(Path.home())
    return "~" + path[len(home):] if path.startswith(home) else path


def tree_panel(tree: Tree) -> Group:
    rows: list[tuple[str, str, str]] = []  # (letter, path, kind)
    rows += [(c, p, "conflict") for c, p in tree.conflicts]
    rows += [(c, p, "staged") for c, p in tree.staged]
    rows += [(c, p, "modified") for c, p in tree.modified]
    rows += [(c, p, "untracked") for c, p in tree.untracked]
    total = len(rows)
    if not rows:
        return section(Text("✔ working tree clean", style=PAL["green"]), "📝 Working tree", PAL["green"], "0")
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=3, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for letter, path, kind in rows[:9]:
        color = PAL["red"] if kind == "conflict" else PAL["green"] if kind == "staged" else PAL[FILE_COLOR.get(letter, "yellow")]
        directory, _, name = path.rpartition("/")
        label = Text(name or path, style=PAL["text"])
        if directory:
            label.append(f"  {directory}/", style=PAL["dim"])
        grid.add_row(pill(letter, color), label)
    if total > 9:
        grid.add_row("", dim(f"+{total - 9} more"))
    legend = Text.assemble(("● ", PAL["green"]), ("staged  ", PAL["dim"]), ("● ", PAL["yellow"]), ("modified  ", PAL["dim"]), ("● ", PAL["sky"]), ("untracked", PAL["dim"]))
    return section(Group(grid, Text(""), legend), "📝 Working tree", PAL["yellow"], str(total))


def commits_panel(commits: list[Commit], result: Result) -> Group:
    if not result.ok:
        return section(unavailable("history", result), "🕘 Recent commits", PAL["sky"])
    if not commits:
        return section(Text("no commits yet", style=PAL["dim"]), "🕘 Recent commits", PAL["sky"], "0")
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=7, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    grid.add_column(width=4, no_wrap=True, justify="right")
    for commit in commits:
        grid.add_row(Text(commit.sha, style=PAL["sky"]), Text(commit.subject, style=PAL["sub"]), dim(commit.age))
    return section(grid, "🕘 Recent commits", PAL["sky"])


def stash_panel(out: str) -> Group | None:
    lines = [ln for ln in out.splitlines() if ln.strip()]
    if not lines:
        return None
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    grid.add_column(width=4, no_wrap=True, justify="right")
    for line in lines[:3]:
        cols = line.split("\t")
        grid.add_row(Text(cols[1] if len(cols) > 1 else line, style=PAL["sub"]), dim(short_age(cols[2]) if len(cols) > 2 else ""))
    if len(lines) > 3:
        grid.add_row(dim(f"+{len(lines) - 3} more"), "")
    return section(grid, "📦 Stashes", PAL["peach"], str(len(lines)))


def branches_panel(branches: list[Branch], result: Result) -> Group:
    if not result.ok:
        return section(unavailable("branches", result), "🌿 Branches", PAL["green"])
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=1, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    grid.add_column(no_wrap=True)
    grid.add_column(width=4, no_wrap=True, justify="right")
    for branch in branches[:6]:
        mark = Text("●", style=PAL["green"]) if branch.current else Text(" ")
        name = Text(branch.name, style=Style(color=PAL["text"], bold=branch.current))
        track = Text()
        if branch.track:
            gone = "gone" in branch.track
            track = pill(branch.track.upper() if gone else branch.track, PAL["red"] if gone else PAL["mauve"])
        grid.add_row(mark, name, track, dim(branch.age))
    return section(grid, "🌿 Branches", PAL["green"], str(len(branches)))


PR_COLOR = {"DRAFT": "dim", "APPROVED": "green", "CHANGES": "red", "REVIEW": "yellow", "OPEN": "blue"}


def prs_panel(mine: list[PR], asked: list[PR], mine_r: Result, asked_r: Result) -> Group:
    if not mine_r.ok and not asked_r.ok:
        return section(unavailable("pull requests", mine_r), "🔀 Pull requests", PAL["mauve"])
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=5, no_wrap=True)
    grid.add_column(width=9, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for pr in mine[:4]:
        grid.add_row(Text(f"#{pr.number}", style=PAL["sky"]), pill(pr.state, PAL[PR_COLOR[pr.state]]), Text(pr.title, style=PAL["text"]))
    if len(mine) > 4:
        grid.add_row("", "", dim(f"+{len(mine) - 4} more of yours"))
    for pr in asked[:3]:
        grid.add_row(Text(f"#{pr.number}", style=PAL["sky"]), pill("REVIEW", PAL["peach"]), Text(f"{pr.title}  ", style=PAL["sub"]) + Text(f"@{pr.author}", style=PAL["dim"]))
    if len(asked) > 3:
        grid.add_row("", "", dim(f"+{len(asked) - 3} more waiting on you"))
    if not mine and not asked:
        grid.add_row("", "", Text("no open pull requests", style=PAL["dim"]))
    count = f"{len(mine)} yours" + (f" · {len(asked)} to review" if asked else "")
    return section(grid, "🔀 Pull requests", PAL["mauve"], count)


def todos_panel(todos: list[Task], name: str) -> Group | None:
    if not todos:
        return None
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=1, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for task in todos[:5]:
        grid.add_row(Text("▌" if task.urgent else "○", style=Style(color=PAL["red"] if task.urgent else PAL["dim"], bold=task.urgent)), Text(task.title, style=PAL["text"] if task.urgent else PAL["sub"]))
    if len(todos) > 5:
        grid.add_row("", dim(f"+{len(todos) - 5} more"))
    return section(grid, "📌 Todos", PAL["pink"], f"mention {name}")


# -------------------------------------------------------------------------- main

NOTE_PROMPT = """You are the lookout on a ship, speaking to its captain: me. Below is the state of one git
repository I am working in. In at most two short sentences (under 40 words in total) tell me where I
seem to have left off and what to do next. Name something specific. Plain text only: no markdown, no
lists, no greeting, and do not call any tools.

{digest}"""


def main(argv: list[str]) -> int:
    if any(a in ("-h", "--help") for a in argv):
        print(__doc__)
        return 0
    want_note = "--note" in argv
    started = time.monotonic()

    console = Console()
    console.width = min(console.width, MAX_WIDTH)
    width = console.width

    top = run(["git", "rev-parse", "--show-toplevel"], timeout=10)
    if not top.ok:
        print("repo-brief: not inside a git repository", file=sys.stderr)
        return 1
    root = top.out.strip()
    name = Path(root).name

    jobs = {
        "status": lambda: git(root, "status", "--porcelain=v2", "--branch"),
        "log": lambda: git(root, "log", "-n", "7", "--pretty=format:%h%x09%s%x09%an%x09%cr"),
        "branches": lambda: git(root, "for-each-ref", "--sort=-committerdate", "--count=8", "refs/heads", "--format=%(refname:short)%09%(committerdate:relative)%09%(upstream:track)%09%(HEAD)"),
        "stash": lambda: git(root, "stash", "list", "--format=%gd%x09%gs%x09%cr"),
        "remote": lambda: git(root, "remote", "get-url", "origin"),
        "mine": lambda: run(["gh", "pr", "list", "--author", "@me", "--state", "open", "--limit", "8", "--json", "number,title,headRefName,isDraft,reviewDecision"], timeout=20) if HAS_GH else Result(False, err="gh not found"),
        "asked": lambda: run(["gh", "pr", "list", "--search", "review-requested:@me", "--state", "open", "--limit", "6", "--json", "number,title,headRefName,isDraft,author"], timeout=20) if HAS_GH else Result(False, err="gh not found"),
        "todos": lambda: run([str(BIN / "todo")], timeout=20),
    }
    results: dict[str, Result] = {}
    with console.status("🔭 reading the repository…", spinner="dots"):
        with ThreadPoolExecutor(max_workers=len(jobs)) as pool:
            futures = {key: pool.submit(fn) for key, fn in jobs.items()}
            results = {key: future.result() for key, future in futures.items()}

    tree = parse_status(results["status"].out)
    commits = parse_commits(results["log"].out)
    branches = parse_branches(results["branches"].out)
    mine = parse_prs(results["mine"])
    asked = parse_prs(results["asked"])
    needle = re.compile(rf"(?<![\w-]){re.escape(name)}(?![\w-])", re.I)
    todos = [t for t in parse_tasks(results["todos"]) if needle.search(t.title)] if results["todos"].ok else []

    # ---- header
    console.print()
    head = Table.grid(expand=True)
    head.add_column(ratio=1)
    head.add_column(justify="right", no_wrap=True)
    wordmark = gradient(name, PAL["sky"], PAL["mauve"], bold=True)
    wordmark.append("  ⎇", style=PAL["blue"])
    head.add_row(wordmark, dim(tilde(root)))
    state = Text()
    state.append_text(pill(tree.branch or "detached", PAL["mauve"]))
    if tree.upstream:
        sync = Text(f"  ↑{tree.ahead} ↓{tree.behind}", style=Style(color=PAL["yellow"] if tree.ahead or tree.behind else PAL["dim"]))
        state.append_text(sync)
        state.append(f"  {tree.upstream}", style=PAL["dim"])
    else:
        state.append("  ")
        state.append_text(pill("NO UPSTREAM", PAL["yellow"]))
    state.append("  ")
    if tree.conflicts:
        state.append_text(pill("CONFLICTS", PAL["red"]))
    elif tree.clean:
        state.append_text(pill("CLEAN", PAL["green"]))
    else:
        state.append_text(pill("DIRTY", PAL["yellow"]))
    rule = gradient("━" * max(width - 2, 10), PAL["blue"], PAL["mauve"])
    console.print(Padding(Group(head, state, rule), (0, 1)))
    console.print()

    # ---- metrics
    wide = width >= 100
    metrics = [
        (len(tree.staged), "STAGED", PAL["green"]),
        (len(tree.modified), "MODIFIED", PAL["yellow"]),
        (len(tree.untracked), "UNTRACKED", PAL["sky"]),
        (tree.ahead, "AHEAD", PAL["mauve"]),
        (tree.behind, "BEHIND", PAL["red"] if tree.behind else PAL["green"]),
    ]
    if not wide:
        metrics = [metrics[0], metrics[1], metrics[3]]
    peak = max(n for n, _, _ in metrics)
    strip = Table.grid(expand=True)
    for _ in metrics:
        strip.add_column(ratio=1, justify="center")
    strip.add_row(*[metric(n, label, color, peak) for n, label, color in metrics])
    console.print(strip)
    console.print()

    # ---- body
    left = [tree_panel(tree), commits_panel(commits, results["log"])]
    stash = stash_panel(results["stash"].out)
    if stash:
        left.append(stash)
    right = [branches_panel(branches, results["branches"]), prs_panel(mine, asked, results["mine"], results["asked"])]
    pinned = todos_panel(todos, name)
    if pinned:
        right.append(pinned)
    if wide:
        body = Table.grid(expand=True, padding=(0, 3))
        body.add_column(ratio=11)
        body.add_column(ratio=9)
        body.add_row(Group(*left), Group(*right))
        console.print(body)
    else:
        console.print(Group(*left, *right))

    if want_note and console.is_terminal:
        files = [p for _, p in (tree.staged + tree.modified + tree.untracked)][:12]
        digest = "\n".join([
            f"Repository: {name}, branch {tree.branch}" + (f", {tree.ahead} ahead / {tree.behind} behind {tree.upstream}" if tree.upstream else ", no upstream"),
            "Changed files: " + (", ".join(files) if files else "none (clean)"),
            "Recent commits: " + "; ".join(f"{c.subject} ({c.age})" for c in commits[:5]),
            "My open PRs: " + ("; ".join(f"#{p.number} {p.title} [{p.state}]" for p in mine[:4]) if mine else "none"),
            "Todos for this repo: " + ("; ".join(t.title for t in todos[:4]) if todos else "none"),
        ])
        with console.status("🦜 the captain is thinking it over…", spinner="dots"):
            note = ask_luffy(NOTE_PROMPT.format(digest=digest), 120)
        console.print()
        if note:
            show_note(console, note, "Where you left off")
        else:
            console.print(Text("  (no note this time)", style=PAL["dim"]))
    console.print()
    console.print(Text(f"  refreshed {time.strftime('%H:%M')} · took {time.monotonic() - started:.0f}s · repo-brief --note adds a note from Luffy", style=PAL["line"]))
    console.print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
