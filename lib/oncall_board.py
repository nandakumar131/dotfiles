"""On-call board: lookout's on-call corner on its own, with nothing else in it.

Straight from their scripts:
  - who is on call right now (rootly oncall)
  - your upcoming on-call shifts (rootly shifts)
  - the open high severity Rootly alerts (rootly list); lower severities are only counted
  - every open follow-up, each with its Slack or mail link (the optional `followups`
    script in $CUSTOM_SCRIPTS)

No tasks, no Jira and no Luffy note, so it is quick. It reuses lookout's parsing and
drawing, so the two stay in step. Run through bin/oncall-board.

  oncall-board          the board; cmd-click a follow-up (or its badge) to open its link
  oncall-board --open N open follow-up N (the number shown on the board) in the browser
"""

from __future__ import annotations

import datetime as dt
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass

from rich.console import Console, Group
from rich.padding import Padding
from rich.style import Style
from rich.table import Table
from rich.text import Text

from dash import PAL, Result, dim, gradient, metric, parse_tasks, pill, run, section, unavailable
from lookout import (  # noqa: E402  (lib/ is on sys.path when run as a script)
    BIN, FOLLOWUPS, HAVE_FOLLOWUPS, MAX_WIDTH, Alert, oncall_panel, parse_alerts, parse_oncall, whoami,
)

SOURCES = {
    "oncall": [str(BIN / "rootly"), "oncall"],
    "shifts": [str(BIN / "rootly"), "shifts"],
    "alerts": [str(BIN / "rootly"), "list"],
}
if HAVE_FOLLOWUPS:
    SOURCES["followups"] = [FOLLOWUPS, "open", "--limit", "500"]


def gather(console: Console) -> dict[str, Result]:
    results: dict[str, Result] = {}
    names = {"oncall": "on-call", "shifts": "schedule", "alerts": "alerts", "followups": "follow-ups"}

    def label() -> str:
        parts = [f"[green]{names[n]} ✔[/]" if n in results else f"[dim]{names[n]} …[/]" for n in SOURCES]
        return "🧭 checking the watch   " + "   ".join(parts)

    with console.status(label(), spinner="dots") as status:
        with ThreadPoolExecutor(max_workers=len(SOURCES)) as pool:
            futures = {pool.submit(run, cmd): name for name, cmd in SOURCES.items()}
            for future in as_completed(futures):
                results[futures[future]] = future.result()
                status.update(label())
    return results


MAX_ALERT_ROWS = 20
AGE_UNITS = {"m": 1, "h": 60, "d": 1440, "w": 10080}


def age_minutes(age: str) -> int:
    """'2h' -> 120, so groups can show their oldest alert. Unknown shapes sort as newest."""
    match = re.fullmatch(r"\s*(\d+)\s*([mhdw])\w*\s*", age)
    return int(match.group(1)) * AGE_UNITS[match.group(2)] if match else 0


def group_alerts(alerts: list[Alert]) -> list[list[Alert]]:
    """Alerts with the same title become one group. Worst first, then triggered, then biggest."""
    groups: dict[str, list[Alert]] = {}
    for alert in alerts:
        groups.setdefault(alert.title, []).append(alert)
    rank = {"high": 0, "critical": 0, "urgent": 0, "medium": 1}
    return sorted(
        groups.values(),
        key=lambda g: (min(rank.get(a.severity.lower(), 2) for a in g), not any(a.triggered for a in g), -len(g)),
    )


def high_alerts_panel(alerts: list[Alert], result: Result, me: str) -> Group:
    """Open high severity alerts, repeats folded into one row with a count. Lower ones are only counted."""
    if not result.ok:
        return section(unavailable("alerts", result), "🚨 High alerts", PAL["red"])
    high = [a for a in alerts if a.high]
    lower = len(alerts) - len(high)
    if not high:
        note = Text("✔ no high severity alerts", style=PAL["green"])
        if lower:
            note = Group(note, dim(f"{lower} lower severity alerts hidden"))
        return section(note, "🚨 High alerts", PAL["green"], "0")
    color = PAL["red"] if any(a.triggered for a in high) else PAL["yellow"]
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=6, no_wrap=True)
    grid.add_column(width=3, no_wrap=True, justify="right")
    grid.add_column(width=6, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    groups = group_alerts(high)
    for group in groups[:MAX_ALERT_ROWS]:
        first = group[0]
        status = pill("TRIG", PAL["red"]) if any(a.triggered for a in group) else pill("ACK", PAL["yellow"])
        oldest = max(group, key=lambda a: age_minutes(a.age))
        title = Text()
        if me and any(me.lower() in a.responders.lower() for a in group):
            title.append("★ ", style=Style(color=PAL["yellow"], bold=True))
        title.append(first.title, style=PAL["text"])
        ident = Text(first.ident, style=PAL["sky"]) if len(group) == 1 else Text(f"×{len(group)}", style=Style(color=PAL["peach"], bold=True))
        grid.add_row(status, dim(oldest.age), ident, title)
    if len(groups) > MAX_ALERT_ROWS:
        rest = sum(len(g) for g in groups[MAX_ALERT_ROWS:])
        grid.add_row("", "", "", dim(f"+{len(groups) - MAX_ALERT_ROWS} more kinds ({rest} alerts)"))
    legend = Text.assemble(
        ("★ ", Style(color=PAL["yellow"], bold=True)), ("assigned to you   ", PAL["dim"]),
        ("×N ", Style(color=PAL["peach"], bold=True)), ("same alert repeated, age is the oldest", PAL["dim"]),
    )
    parts: list = [grid, Text(""), legend]
    if lower:
        parts.append(dim(f"{lower} lower severity alerts hidden"))
    triggered = sum(a.triggered for a in high)
    return section(Group(*parts), "🚨 High alerts", color, f"{len(high)} open · {triggered} triggered")


# ------------------------------------------------------------------- upcoming shifts

ROLES = ("Primary", "Secondary", "Tertiary")
ROLE_STYLE = {"Primary": ("P", PAL["green"]), "Secondary": ("S", PAL["yellow"]), "Tertiary": ("T", PAL["dim"])}
MERGE_GAP = dt.timedelta(hours=13)  # a night shift ends 07:30 and the next starts 19:30


@dataclass
class Block:
    start: dt.datetime
    end: dt.datetime
    role: str
    rotations: list[str]


def parse_shifts(result: Result) -> list[Block]:
    """`rootly shifts` prints one line per Rootly shift (often one per night). Join consecutive nights of
    a schedule into one block, then join schedules that cover exactly the same time in the same role."""
    per_schedule: dict[str, list[tuple[dt.datetime, dt.datetime]]] = {}
    for line in result.out.splitlines():
        cols = line.split("\t")
        if len(cols) < 3:
            continue
        try:
            per_schedule.setdefault(cols[2], []).append((dt.datetime.fromisoformat(cols[0]), dt.datetime.fromisoformat(cols[1])))
        except ValueError:
            continue
    merged: dict[tuple, Block] = {}
    for schedule, spans in per_schedule.items():
        role = next((r for r in ROLES if r.lower() in schedule.lower()), "")
        rotation = re.sub(r"^Roster\s+", "", schedule)
        rotation = re.sub(r"\s*On-Call Schedule$", "", rotation)
        rotation = re.sub(rf"\s*{role}\s*$", "", rotation) if role else rotation
        blocks: list[list[dt.datetime]] = []
        for start, end in sorted(spans):
            if blocks and start - blocks[-1][1] <= MERGE_GAP:
                blocks[-1][1] = max(blocks[-1][1], end)
            else:
                blocks.append([start, end])
        for start, end in blocks:
            block = merged.setdefault((start, end, role), Block(start, end, role, []))
            if rotation not in block.rotations:
                block.rotations.append(rotation)
    return sorted(merged.values(), key=lambda b: (b.start, ROLES.index(b.role) if b.role in ROLES else 9))


def when(moment: dt.datetime) -> str:
    return moment.astimezone().strftime("%a %-d %b %H:%M")


def relative(moment: dt.datetime) -> str:
    delta = moment - dt.datetime.now().astimezone()
    days = delta.days
    if days >= 1:
        return f"in {days}d"
    hours = int(delta.total_seconds() // 3600)
    return f"in {hours}h" if hours >= 1 else "soon"


def shifts_panel(blocks: list[Block], result: Result, limit: int = 5) -> Group:
    label, color = "🗓 My upcoming on-call", PAL["mauve"]
    if not result.ok:
        return section(unavailable("schedule", result), label, color)
    now = dt.datetime.now().astimezone()
    blocks = [b for b in blocks if b.end > now]
    if not blocks:
        return section(Text("nothing scheduled in the next 60 days", style=PAL["dim"]), label, color, "0")
    rows: list = []
    for block in blocks[:limit]:
        letter, tint = ROLE_STYLE.get(block.role, (block.role[:1] or "?", PAL["dim"]))
        line = Table.grid(padding=(0, 1))
        line.add_column(width=3, no_wrap=True)
        line.add_column(no_wrap=True)
        line.add_column(no_wrap=True)
        line.add_row(pill(letter, tint), Text(f"{when(block.start)} → {when(block.end)}", style=PAL["text"]), dim(relative(block.start)))
        rows.append(line)
        rows.append(Padding(Text(", ".join(block.rotations), style=PAL["sub"], no_wrap=True, overflow="ellipsis"), (0, 0, 0, 4)))
    if len(blocks) > limit:
        rows.append(dim(f"+{len(blocks) - limit} more shifts"))
    return section(Group(*rows), label, color, f"{len(blocks)} ahead")


# ------------------------------------------------------------------------- follow-ups


@dataclass
class FollowUp:
    title: str
    urgent: bool
    url: str


LINK_AT_END = re.compile(r"\s*<(https?://[^>]+)>\s*$")


def parse_followup_items(result: Result) -> list[FollowUp]:
    """Like lookout's parse_followups, but keeps each item's link instead of dropping it."""
    items: list[FollowUp] = []
    seen: set[str] = set()
    for line in result.out.splitlines():
        match = LINK_AT_END.search(line)
        url = match.group(1) if match else ""
        text = LINK_AT_END.sub("", line)
        text = re.sub(r"(?<!\S)#(?=[\w-])", "", text)  # keep "#channel" names; parse_tasks strips #tags
        tasks = parse_tasks(Result(True, text, ""))
        if tasks and tasks[0].title.lower() not in seen:
            seen.add(tasks[0].title.lower())
            items.append(FollowUp(tasks[0].title, tasks[0].urgent, url))
    return items


def source_of(url: str) -> tuple[str, str]:
    if "slack.com" in url:
        return "slack", PAL["mauve"]
    if "mail.google.com" in url:
        return "mail", PAL["sky"]
    return ("link", PAL["dim"]) if url else ("", PAL["dim"])


def followups_panel(items: list[FollowUp], result: Result | None) -> Group:
    label, color = "📬 Follow-ups", PAL["blue"]
    if result is None:
        return section(dim("not set up (needs the followups script in $CUSTOM_SCRIPTS)"), label, color)
    if not result.ok:
        return section(unavailable("follow-ups", result), label, color)
    if not items:
        return section(Text("nothing waiting on you", style=Style(color=PAL["dim"], italic=True)), label, color, "0")
    grid = Table.grid(padding=(0, 1), expand=True)
    grid.add_column(width=3, no_wrap=True, justify="right")
    grid.add_column(width=7, no_wrap=True)
    grid.add_column(ratio=1, no_wrap=True, overflow="ellipsis")
    for number, item in enumerate(items, 1):
        name, tint = source_of(item.url)
        # The badge and the title are both OSC 8 hyperlinks: cmd-click (or ctrl-click) opens the link.
        link = {"link": item.url} if item.url else {}
        badge = Text(f" {name} ", style=Style(color=PAL["crust"], bgcolor=tint, bold=True, **link)) if name else Text("")
        style = Style(color=PAL["text"], bold=True, **link) if item.urgent else Style(color=PAL["sub"], **link)
        grid.add_row(dim(str(number)), badge, Text(item.title, style=style))
    hint = dim("cmd-click a title or badge to open it, or run: oncall-board --open N")
    return section(Group(grid, Text(""), hint), label, color, str(len(items)))


def open_followup(number: str) -> int:
    """oncall-board --open N: fetch only the follow-ups and open item N's link."""
    if not HAVE_FOLLOWUPS:
        print("oncall-board: no followups script ($CUSTOM_SCRIPTS is not set)", file=sys.stderr)
        return 1
    if not number.isdigit() or int(number) < 1:
        print("oncall-board: --open needs the number shown beside a follow-up", file=sys.stderr)
        return 2
    result = run(SOURCES["followups"])
    if not result.ok:
        print(f"oncall-board: follow-ups unavailable: {result.err.strip() or 'failed'}", file=sys.stderr)
        return 1
    items = parse_followup_items(result)
    index = int(number)
    if index > len(items):
        print(f"oncall-board: there are only {len(items)} follow-ups", file=sys.stderr)
        return 1
    item = items[index - 1]
    if not item.url:
        print(f"oncall-board: follow-up {index} has no link: {item.title}", file=sys.stderr)
        return 1
    subprocess.run(["open", item.url], check=False)
    print(f"opened {index}: {item.title[:70]}")
    return 0


def header(width: int, name: str, state: tuple[str, str, str], on_call: bool) -> Padding:
    now = dt.datetime.now()
    top = Table.grid(expand=True)
    top.add_column(ratio=1)
    top.add_column(justify="right", no_wrap=True)
    wordmark = gradient("O N - C A L L", PAL["yellow"], PAL["peach"], bold=True)
    wordmark.append("  🧭", style=PAL["blue"])
    top.add_row(wordmark, Text(now.strftime("%a %-d %b · %H:%M"), style=Style(color=PAL["sub"])))

    status = Text()
    status.append_text(pill(state[0], state[1]))
    status.append(f"  {state[2]}", style=PAL["dim"])
    if on_call:
        status.append("  ")
        status.append_text(pill("ON CALL", PAL["yellow"]))
    rule = gradient("━" * max(width - 2, 10), PAL["yellow"], PAL["peach"])
    return Padding(Group(top, status, rule), (0, 1, 0, 1))


def main(argv: list[str]) -> int:
    if any(a in ("-h", "--help") for a in argv):
        print(__doc__)
        return 0
    if "--open" in argv:
        position = argv.index("--open")
        return open_followup(argv[position + 1] if position + 1 < len(argv) else "")
    started = time.monotonic()
    console = Console()
    console.width = min(console.width, MAX_WIDTH)
    width = console.width
    me = whoami()

    results = gather(console)
    alerts = parse_alerts(results["alerts"])
    duties = parse_oncall(results["oncall"])
    blocks = parse_shifts(results["shifts"])
    followups = parse_followup_items(results["followups"]) if "followups" in results else []

    high = [a for a in alerts if a.high]
    high_triggered = [a for a in high if a.triggered]
    if high_triggered:
        state = ("ROUGH SEAS", PAL["red"], "a high alert needs acknowledging")
    elif high:
        state = ("CHOPPY", PAL["yellow"], "high alerts are open")
    else:
        state = ("CALM SEAS", PAL["green"], "no high severity alerts")

    oncall, on_call = oncall_panel(duties, results["oncall"], me)

    console.print()
    console.print(header(width, me, state, on_call))
    console.print()

    wide = width >= 100
    metrics = [
        (len(high_triggered), "HIGH TRIGGERED", PAL["red"] if high_triggered else PAL["green"]),
        (len(high), "HIGH ALERTS", PAL["red"] if high else PAL["green"]),
        *([(len(followups), "FOLLOW-UPS", PAL["blue"])] if "followups" in results else []),
    ]
    if not wide:
        metrics = [metrics[0], metrics[-1]]
    peak = max(n for n, _, _ in metrics)
    strip = Table.grid(expand=True)
    for _ in metrics:
        strip.add_column(ratio=1, justify="center")
    strip.add_row(*[metric(n, label, color, peak) for n, label, color in metrics])
    console.print(strip)
    console.print()

    left = [oncall, shifts_panel(blocks, results["shifts"]), high_alerts_panel(alerts, results["alerts"], me)]
    right = [followups_panel(followups, results.get("followups"))]
    if wide:
        body = Table.grid(expand=True, padding=(0, 3))
        body.add_column(ratio=11)
        body.add_column(ratio=9)
        body.add_row(Group(*left), Group(*right))
        console.print(body)
    else:
        console.print(Group(*left, *right))

    console.print()
    console.print(Text(f"  refreshed {dt.datetime.now():%H:%M} · took {time.monotonic() - started:.0f}s", style=PAL["line"]))
    console.print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
