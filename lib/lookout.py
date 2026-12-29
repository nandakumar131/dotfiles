"""Lookout: the crow's-nest dashboard for the start of your day.

It reads your tasks (todo), your follow-ups (an optional `followups` script in
$CUSTOM_SCRIPTS; the panel is hidden without it), who is on call and the open alerts (rootly) and your
open Jira tickets (jira) straight from their scripts, shows them as a dashboard,
and then asks Luffy for a two-sentence "captain's note" on what to do first.
The dashboard appears as soon as the data is in; the note follows.

Run through bin/lookout, which finds a Python that has `rich` (Luffy's venv).

  lookout             the dashboard and the captain's note
  lookout --no-note   the dashboard only (no model involved, a few seconds)
"""

from __future__ import annotations

import datetime as dt
import os
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

from rich.console import Console, Group
from rich.padding import Padding
from rich.style import Style
from rich.table import Table
from rich.text import Text

from dash import (  # noqa: E402  (lib/ is on sys.path when run as a script)
    PAL, Result, Task, ask_luffy, dim, gradient, metric, parse_tasks, pill, run, section, show_note, unavailable,
)

BIN = Path(os.environ.get("LOOKOUT_BIN_DIR") or Path(__file__).resolve().parent.parent / "bin")
# Optional private scripts live in $CUSTOM_SCRIPTS (set in ~/.config/zsh/env.local,
# which bin/lookout loads). Nothing there is required.
CUSTOM_SCRIPTS = os.environ.get("CUSTOM_SCRIPTS", "")
FOLLOWUPS = os.path.join(os.path.expanduser(CUSTOM_SCRIPTS), "followups") if CUSTOM_SCRIPTS else ""
HAVE_FOLLOWUPS = bool(FOLLOWUPS) and os.access(FOLLOWUPS, os.X_OK)
MAX_WIDTH = int(os.environ.get("LOOKOUT_MAX_WIDTH", "160"))  # both dashboards; the terminal width caps it
NOTE_TIMEOUT = 120

# --------------------------------------------------------------------------- data


SOURCES = {
    "today": [str(BIN / "todo"), "today"],
    "review": [str(BIN / "todo"), "review"],
    "progress": [str(BIN / "todo"), "inprogress"],
    "oncall": [str(BIN / "rootly"), "oncall"],
    "alerts": [str(BIN / "rootly"), "list"],
    "jira": [str(BIN / "jira"), "list", "--member", "me"],
}
if HAVE_FOLLOWUPS:
    SOURCES["followups"] = [FOLLOWUPS, "open", "--limit", "100"]
# What the progress line calls each group of sources.
GROUPS = {"tasks": ("today", "review", "progress"), "on-call": ("oncall",), "alerts": ("alerts",), "jira": ("jira",)}
if HAVE_FOLLOWUPS:
    GROUPS["follow-ups"] = ("followups",)


def gather(console: Console) -> dict[str, Result]:
    results: dict[str, Result] = {}

    def label() -> str:
        parts = []
        for group, members in GROUPS.items():
            finished = all(m in results for m in members)
            parts.append(f"[green]{group} ✔[/]" if finished else f"[dim]{group} …[/]")
        return "🔭 scanning the horizon   " + "   ".join(parts)

    with console.status(label(), spinner="dots") as status:
        with ThreadPoolExecutor(max_workers=len(SOURCES)) as pool:
            futures = {pool.submit(run, cmd): name for name, cmd in SOURCES.items()}
            for future in as_completed(futures):
                name = futures[future]
                results[name] = future.result()
                status.update(label())
    return results


# ------------------------------------------------------------------------ parsing

@dataclass
class Alert:
    ident: str
    status: str
    severity: str
    age: str
    responders: str
    title: str

    @property
    def high(self) -> bool:
        return self.severity.lower() in {"high", "critical", "urgent"}

    @property
    def triggered(self) -> bool:
        return self.status.lower() == "triggered"


def tidy_alert_title(title: str) -> str:
    title = re.sub(r"^(CRITICAL|WARNING|ERROR|INFO)\s*:\s*", "", title.strip(), flags=re.I)
    title = re.sub(r"\s*\[[^\]]*\]\s*$", "", title)  # trailing "[alert group]"
    title = re.sub(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\s+", "", title)  # leading uuid
    return re.sub(r"\s+", " ", title)


def parse_alerts(result: Result) -> list[Alert]:
    alerts: list[Alert] = []
    for line in result.out.splitlines():
        cols = line.split("\t")
        if len(cols) < 6:
            continue
        alerts.append(Alert(cols[0], cols[1], cols[2], cols[3], cols[4], tidy_alert_title(cols[5])))
    rank = {"high": 0, "critical": 0, "urgent": 0, "medium": 1}
    return sorted(alerts, key=lambda a: (rank.get(a.severity.lower(), 2), not a.triggered))


@dataclass
class Duty:
    rule: str
    roles: list[tuple[str, str]]  # (role, person)
    ends: dt.datetime | None


def parse_oncall(result: Result) -> list[Duty]:
    rules: dict[str, Duty] = {}
    for line in result.out.splitlines():
        cols = line.split("\t")
        if len(cols) < 4:
            continue
        rank, rule, person, schedule = cols[0], cols[1], cols[2], cols[3]
        rule = re.sub(r"^Roster\s+", "", rule)
        rule = re.sub(r"\s+Escalation Rule$", "", rule)
        role = next((r for r in ("Primary", "Secondary", "Tertiary") if r.lower() in schedule.lower()), None)
        role = role or f"#{rank}"
        ends = None
        if len(cols) > 5:
            try:
                ends = dt.datetime.fromisoformat(cols[5])
            except ValueError:
                pass
        duty = rules.setdefault(rule, Duty(rule, [], ends))
        if (role, person) not in duty.roles:
            duty.roles.append((role, person))
        if ends and (duty.ends is None or ends < duty.ends):
            duty.ends = ends
    return list(rules.values())


@dataclass
class Ticket:
    key: str
    status: str
    priority: str
    title: str


def parse_jira(result: Result) -> list[Ticket]:
    tickets = []
    for line in result.out.splitlines():
        cols = line.split("\t")
        if len(cols) >= 6:
            tickets.append(Ticket(cols[1], cols[2], cols[3], re.sub(r"\s+", " ", cols[5])))
    rank = {"highest": 0, "critical": 0, "high": 1, "medium": 2, "low": 3, "lowest": 4}
    return sorted(tickets, key=lambda t: rank.get(t.priority.lower(), 2))


def parse_followups(result: Result) -> list[Task]:
    """`followups` prints `- [ ] text <link>`; drop the link so it reads as a task."""
    cleaned = re.sub(r"\s*<https?://[^>]*>\s*$", "", result.out, flags=re.M)
    cleaned = re.sub(r"(?<!\S)#(?=[\w-])", "", cleaned)  # keep "#channel" names; parse_tasks strips #tags
    return parse_tasks(Result(result.ok, cleaned, result.err))


def whoami() -> str:
    out = run(["git", "config", "user.name"], timeout=5)
    name = out.out.strip() if out.ok else ""
    return name or os.environ.get("USER", "")


# ------------------------------------------------------------------------ drawing

def task_panel(label: str, color: str, tasks: list[Task], limit: int, result: Result) -> Group:
    color = PAL[color]
    if not result.ok:
        return section(unavailable(label.lower(), result), label, color)
    if not tasks:
        return section(Text("nothing here, smooth sailing", style=Style(color=PAL["dim"], italic=True)), label, color, "0")
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=1, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for task in tasks[:limit]:
        if task.urgent:
            grid.add_row(Text("▌", style=Style(color=PAL["red"], bold=True)), Text(task.title, style=Style(color=PAL["text"], bold=True)))
        else:
            grid.add_row(Text("○", style=PAL["dim"]), Text(task.title, style=PAL["sub"]))
    if len(tasks) > limit:
        grid.add_row("", dim(f"+{len(tasks) - limit} more"))
    return section(grid, label, color, str(len(tasks)))


def alert_panel(alerts: list[Alert], result: Result, me: str) -> Group:
    if not result.ok:
        return section(unavailable("alerts", result), "🚨 Alerts", PAL["red"])
    high = [a for a in alerts if a.high]
    other = [a for a in alerts if not a.high]
    if not alerts:
        return section(Text("✔ the horizon is clear", style=PAL["green"]), "🚨 Alerts", PAL["green"], "0")
    color = PAL["red"] if any(a.triggered for a in high) else PAL["yellow"] if high else PAL["green"]
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=6, no_wrap=True)
    grid.add_column(width=3, no_wrap=True, justify="right")
    grid.add_column(width=6, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for alert in high[:5]:
        status = pill("TRIG", PAL["red"]) if alert.triggered else pill("ACK", PAL["yellow"])
        title = Text()
        if me and me.lower() in alert.responders.lower():
            title.append("★ ", style=Style(color=PAL["yellow"], bold=True))
        title.append(alert.title, style=PAL["text"])
        grid.add_row(status, dim(alert.age), Text(alert.ident, style=PAL["sky"]), title)
    if len(high) > 5:
        grid.add_row("", "", "", dim(f"+{len(high) - 5} more high"))
    if other:
        triggered = sum(a.triggered for a in other)
        grid.add_row("", "", "", dim(f"+{len(other)} lower severity · {triggered} triggered"))
    if not high:
        grid.add_row("", "", "", Text("✔ no high severity alerts", style=PAL["green"]))
    legend = Text.assemble(("★ ", Style(color=PAL["yellow"], bold=True)), ("assigned to you", PAL["dim"]))
    count = f"{len(high)} high" + (f" · {len(other)} lower" if other else "")
    return section(Group(grid, Text(""), legend), "🚨 Alerts", color, count)


def shift_end(moment: dt.datetime | None) -> str:
    if not moment:
        return ""
    local = moment.astimezone()
    now = dt.datetime.now().astimezone()
    fmt = "%H:%M" if local.date() == now.date() else "%a %H:%M"
    return f"until {local.strftime(fmt)}"


def oncall_panel(duties: list[Duty], result: Result, me: str) -> tuple[Group, bool]:
    if not result.ok:
        return section(unavailable("on-call", result), "🧭 On-call", PAL["blue"]), False
    if not duties:
        return section(Text("nobody found for this shift", style=PAL["dim"]), "🧭 On-call", PAL["blue"]), False
    is_me = lambda person: bool(me) and me.lower() == person.lower()  # noqa: E731
    on_call = any(is_me(person) for d in duties for _, person in d.roles)
    roles = {"Primary": ("P", PAL["green"]), "Secondary": ("S", PAL["yellow"]), "Tertiary": ("T", PAL["dim"])}
    blocks: list = []
    for duty in duties:
        blocks.append(Text.assemble((duty.rule, Style(color=PAL["text"], bold=True)), ("  " + shift_end(duty.ends), PAL["dim"])))
        grid = Table.grid(padding=(0, 1))
        grid.add_column(width=3, no_wrap=True)
        grid.add_column(no_wrap=True, overflow="ellipsis")
        for role, person in duty.roles:
            letter, color = roles.get(role, (role[:1], PAL["dim"]))
            name = Text(person, style=Style(color=PAL["yellow"] if is_me(person) else PAL["sub"], bold=is_me(person)))
            if is_me(person):
                name.append("  ◀ you", style=Style(color=PAL["yellow"], bold=True))
            grid.add_row(pill(letter, color), name)
        blocks.append(grid)
        if duty is not duties[-1]:
            blocks.append(Text(""))
    return section(Group(*blocks), "🧭 On-call", PAL["yellow"] if on_call else PAL["blue"], "you're up" if on_call else None), on_call


STATUS_COLOR = {"in progress": "yellow", "in review": "mauve", "blocked": "red", "done": "green", "to do": "dim"}


def jira_panel(tickets: list[Ticket], result: Result) -> Group:
    color = PAL["green"]
    if not result.ok:
        return section(unavailable("jira", result), "🎫 Jira", color)
    if not tickets:
        return section(Text("no open tickets", style=PAL["dim"]), "🎫 Jira", color, "0")
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(no_wrap=True)
    grid.add_column(no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for ticket in tickets[:6]:
        tint = PAL[STATUS_COLOR.get(ticket.status.lower(), "sky")]
        grid.add_row(Text(ticket.key, style=PAL["sky"]), pill(ticket.status.upper()[:12], tint), Text(ticket.title, style=PAL["sub"]))
    if len(tickets) > 6:
        grid.add_row("", "", dim(f"+{len(tickets) - 6} more"))
    return section(grid, "🎫 Jira", color, str(len(tickets)))


def header(width: int, name: str, sea: tuple[str, str, str], on_call: bool) -> Padding:
    now = dt.datetime.now()
    greeting = "Good morning" if now.hour < 12 else "Good afternoon" if now.hour < 18 else "Good evening"
    first = name.split()[0] if name else ""

    top = Table.grid(expand=True)
    top.add_column(ratio=1)
    top.add_column(justify="right", no_wrap=True)
    wordmark = gradient("L O O K O U T", PAL["sky"], PAL["mauve"], bold=True)
    wordmark.append("  ⚓", style=PAL["blue"])
    top.add_row(wordmark, Text(now.strftime("%a %-d %b · %H:%M"), style=Style(color=PAL["sub"])))

    hello = Text()
    hello.append(f"{greeting}{', ' + first if first else ''}.  ", style=Style(color=PAL["text"], bold=True))
    hello.append_text(pill(sea[0], sea[1]))
    hello.append(f"  {sea[2]}", style=PAL["dim"])
    if on_call:
        hello.append("  ")
        hello.append_text(pill("ON CALL", PAL["yellow"]))
    rule = gradient("━" * max(width - 2, 10), PAL["blue"], PAL["mauve"])
    return Padding(Group(top, hello, rule), (0, 1, 0, 1))


# -------------------------------------------------------------------- captain's note


def build_digest(today, review, progress, alerts, duties, tickets, me, followups=()) -> str:
    lines = [f"Now: {dt.datetime.now().strftime('%A %-d %B, %H:%M')}"]
    urgent = [t.title for t in today + progress if t.urgent]
    if urgent:
        lines.append("Urgent tasks: " + "; ".join(dict.fromkeys(urgent)))
    lines.append("Today: " + "; ".join(t.title for t in today[:8]) if today else "Today: nothing")
    if review:
        lines.append("To review: " + "; ".join(t.title for t in review[:6]))
    if progress:
        lines.append("In progress: " + "; ".join(t.title for t in progress[:6]))
    high = [a for a in alerts if a.high]
    if high:
        lines.append(
            "High alerts: "
            + "; ".join(f"{a.title} ({a.status}, {a.age}{', mine' if me and me.lower() in a.responders.lower() else ''})" for a in high[:5])
        )
    else:
        lines.append("High alerts: none")
    if any(me and me.lower() == p.lower() for d in duties for _, p in d.roles):
        lines.append("I am on call right now.")
    if followups:
        lines.append(f"Follow-ups ({len(followups)} open): " + "; ".join(t.title for t in followups[:5]))
    if tickets:
        lines.append("Jira: " + "; ".join(f"{t.key} {t.title} [{t.status}]" for t in tickets[:5]))
    return "\n".join(lines)


NOTE_PROMPT = """You are the lookout on a ship, speaking to its captain: me. Below is my day at a glance.
In at most two short sentences (under 40 words in total) tell me what to tackle first and flag anything
risky. Name a specific item. Plain text only: no markdown, no lists, no greeting, and do not call any tools.

{digest}"""


def captain_note(digest: str) -> str | None:
    return ask_luffy(NOTE_PROMPT.format(digest=digest), NOTE_TIMEOUT)


# ------------------------------------------------------------------------------ main


def main(argv: list[str]) -> int:
    if any(a in ("-h", "--help") for a in argv):
        print(__doc__)
        return 0
    want_note = "--no-note" not in argv
    started = time.monotonic()

    console = Console()
    console.width = min(console.width, MAX_WIDTH)
    width = console.width
    me = whoami()

    results = gather(console)
    today = parse_tasks(results["today"])
    review = parse_tasks(results["review"])
    progress = parse_tasks(results["progress"])
    alerts = parse_alerts(results["alerts"])
    duties = parse_oncall(results["oncall"])
    tickets = parse_jira(results["jira"])
    followups = parse_followups(results["followups"]) if "followups" in results else []

    high = [a for a in alerts if a.high]
    urgent = len({t.title for t in today + progress if t.urgent})
    if any(a.triggered for a in high):
        sea = ("ROUGH SEAS", PAL["red"], "a high alert needs acknowledging")
    elif high or urgent:
        sea = ("CHOPPY", PAL["yellow"], "keep an eye on the horizon")
    else:
        sea = ("CALM SEAS", PAL["green"], "nothing is on fire")

    oncall, on_call = oncall_panel(duties, results["oncall"], me)

    console.print()
    console.print(header(width, me, sea, on_call))
    console.print()

    wide = width >= 100
    metrics = [
        (urgent, "URGENT", PAL["red"] if urgent else PAL["green"]),
        (len(today), "TODAY", PAL["sky"]),
        (len(review), "TO REVIEW", PAL["mauve"]),
        (len(progress), "IN PROGRESS", PAL["yellow"]),
        *([(len(followups), "FOLLOW-UPS", PAL["blue"])] if "followups" in results else []),
        (len(high), "HIGH ALERTS", PAL["red"] if high else PAL["green"]),
    ]
    if not wide:
        metrics = [metrics[0], metrics[1], metrics[-1]]
    peak = max(n for n, _, _ in metrics)
    strip = Table.grid(expand=True)
    for _ in metrics:
        strip.add_column(ratio=1, justify="center")
    strip.add_row(*[metric(n, label, color, peak) for n, label, color in metrics])
    console.print(strip)
    console.print()

    left = [
        task_panel("🔥 Today", "sky", today, 8, results["today"]),
        task_panel("👀 To review", "mauve", review, 5, results["review"]),
        task_panel("🔨 In progress", "yellow", progress, 5, results["progress"]),
    ]
    if "followups" in results:
        left.append(task_panel("📬 Follow-ups", "blue", followups, 5, results["followups"]))
    right = [alert_panel(alerts, results["alerts"], me), oncall, jira_panel(tickets, results["jira"])]
    if wide:
        body = Table.grid(expand=True, padding=(0, 3))
        body.add_column(ratio=11)
        body.add_column(ratio=9)
        body.add_row(Group(*left), Group(*right))
        console.print(body)
    else:
        console.print(Group(*left, *right))

    if want_note and console.is_terminal:
        digest = build_digest(today, review, progress, alerts, duties, tickets, me, followups)
        with console.status("🦜 the captain is thinking it over…", spinner="dots"):
            note = captain_note(digest)
        console.print()
        if note:
            show_note(console, note, "Captain's note")
        else:
            console.print(Text("  (no captain's note this time)", style=PAL["dim"]))
    took = time.monotonic() - started
    console.print()
    console.print(Text(f"  refreshed {dt.datetime.now():%H:%M} · took {took:.0f}s · lookout --no-note skips the note", style=PAL["line"]))
    console.print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
