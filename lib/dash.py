"""Shared drawing and subprocess helpers for the dotfiles' terminal dashboards
(lookout, repo-brief): the Catppuccin palette, pixel digits, badges, borderless
sections and a safe way to run a script and read what it prints.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import textwrap
import time
from dataclasses import dataclass
from pathlib import Path

from rich.console import Console, Group
from rich.padding import Padding
from rich.style import Style
from rich.text import Text

@dataclass
class Result:
    ok: bool
    out: str = ""
    err: str = ""


def run(cmd: list[str], timeout: int = 30) -> Result:
    """Run a script with no stdin and no terminal, so nothing can prompt."""
    env = {**os.environ, "NO_COLOR": "1"}
    env.pop("FORCE_COLOR", None)
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
            env=env,
            check=False,
        )
    except FileNotFoundError:
        return Result(False, err=f"{Path(cmd[0]).name} not found")
    except subprocess.TimeoutExpired:
        return Result(False, err=f"timed out after {timeout}s")
    except OSError as exc:
        return Result(False, err=str(exc))
    return Result(proc.returncode == 0, proc.stdout, proc.stderr)


def reason(result: Result) -> str:
    """One short line saying why a source failed."""
    for text in (result.err, result.out):
        for line in text.splitlines():
            line = re.sub(r"^\s*(ERROR|error):?\s*", "", line).strip()
            if line:
                if "gh auth login" in line:
                    return "gh is not signed in (run: gh auth login)"
                if "401" in line:
                    return "sign-in expired (401), log in again"
                return line[:70] + "…" if len(line) > 70 else line
    return "failed"


# Catppuccin Mocha, to match the terminal theme. Rich downgrades it on 256-colour terminals.
PAL = {
    "red": "#f38ba8", "peach": "#fab387", "yellow": "#f9e2af", "green": "#a6e3a1",
    "teal": "#94e2d5", "sky": "#89dceb", "blue": "#89b4fa", "mauve": "#cba6f7",
    "pink": "#f5c2e7", "text": "#cdd6f4", "sub": "#a6adc8", "dim": "#6c7086",
    "line": "#45475a", "crust": "#11111b",
}

# Pixel digits (3x5 bitmaps) drawn with half blocks: 3 text rows, solid and compact.
BITMAPS = {
    "0": ("111", "101", "101", "101", "111"),
    "1": ("010", "110", "010", "010", "111"),
    "2": ("111", "001", "111", "100", "111"),
    "3": ("111", "001", "111", "001", "111"),
    "4": ("101", "101", "111", "001", "001"),
    "5": ("111", "100", "111", "001", "111"),
    "6": ("111", "100", "111", "101", "111"),
    "7": ("111", "001", "001", "001", "001"),
    "8": ("111", "101", "111", "101", "111"),
    "9": ("111", "101", "111", "001", "111"),
}
HALF = {(0, 0): " ", (1, 0): "▀", (0, 1): "▄", (1, 1): "█"}


def glyph(digit: str) -> list[str]:
    rows = list(BITMAPS[digit]) + ["000"]  # pad to 6 pixel rows = 3 text rows
    return ["".join(HALF[(int(rows[r][c]), int(rows[r + 1][c]))] for c in range(3)) for r in (0, 2, 4)]


def big(number: int) -> str:
    glyphs = [glyph(d) for d in str(min(max(number, 0), 99))]
    return "\n".join("  ".join(g[row] for g in glyphs) for row in range(3))


def hex_rgb(value: str) -> tuple[int, int, int]:
    return int(value[1:3], 16), int(value[3:5], 16), int(value[5:7], 16)


def lerp(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> str:
    r, g, bl = (round(x + (y - x) * t) for x, y in zip(a, b))
    return f"#{r:02x}{g:02x}{bl:02x}"


def gradient(text: str, start: str, end: str, bold: bool = False) -> Text:
    a, b = hex_rgb(start), hex_rgb(end)
    out = Text()
    visible = [i for i, c in enumerate(text) if c != " "]
    last = max(len(visible) - 1, 1)
    for index, char in enumerate(text):
        position = visible.index(index) / last if index in visible else 0
        out.append(char, style=Style(color=lerp(a, b, position), bold=bold))
    return out


def pill(label: str, color: str) -> Text:
    """A small coloured badge: dark text on a coloured background."""
    return Text(f" {label} ", style=Style(color=PAL["crust"], bgcolor=color, bold=True))


def dim(text: str) -> Text:
    return Text(text, style=PAL["dim"])


def section(body, label: str, color: str, count: str | None = None) -> Group:
    """A borderless block: a badge heading, the content indented under it, then a gap."""
    title = Text()
    title.append_text(pill(label, color))
    if count:
        title.append(f"  {count}", style=Style(color=color, bold=True))
    return Group(title, Padding(body, (0, 0, 0, 1)), Text(""))


def unavailable(name: str, result: Result) -> Text:
    return Text(f"{name} unavailable: {reason(result)}", style=Style(color=PAL["dim"], italic=True))


def metric(number: int, label: str, color: str, peak: int) -> Group:
    filled = round(10 * number / peak) if peak else 0
    bar = Text(justify="center")
    bar.append("━" * filled, style=color)
    bar.append("━" * (10 - filled), style=PAL["line"])
    return Group(
        Text(big(number), style=Style(color=color, bold=True), justify="center"),
        Text(label, style=Style(color=PAL["sub"]), justify="center"),
        bar,
    )


# --------------------------------------------------------------------------- tasks

LINK = re.compile(r"\[([^\]]*)\]\([^)]*\)")
WIKI = re.compile(r"\[\[(?:[^\]|]*\|)?([^\]]*)\]\]")
TAG = re.compile(r"(?<!\S)#[\w/-]+")
URL = re.compile(r"https?://\S+")


@dataclass
class Task:
    title: str
    urgent: bool


def parse_tasks(result: Result) -> list[Task]:
    tasks: list[Task] = []
    seen: set[str] = set()
    for raw in result.out.splitlines():
        if not raw.strip().startswith("-"):
            continue
        urgent = "⏫" in raw
        text = re.sub(r"^\s*-\s*(\[[ xX]\]\s*)?", "", raw)
        text = WIKI.sub(r"\1", text)
        text = LINK.sub(r" \1 ", text)
        text = URL.sub("", text.replace("⏫", " "))
        text = TAG.sub("", text)
        text = re.sub(r"\s+", " ", text).strip(" .:;-")
        if text and text.lower() not in seen:
            seen.add(text.lower())
            tasks.append(Task(text, urgent))
    return sorted(tasks, key=lambda t: not t.urgent)  # stable: urgent first


# ------------------------------------------------------------------------- luffy note


def ask_luffy(prompt: str, timeout: int = 120) -> str | None:
    """One stateless question to Luffy; the plain answer, or None if it failed."""
    luffy = os.environ.get("LUFFY_BIN") or shutil.which("luffy")
    if not luffy:
        return None
    result = run([luffy, "-p", prompt, "--no-stdin", "--no-context", "--plain"], timeout=timeout)
    text = re.sub(r"[*_`#>]+", "", result.out).strip()
    text = re.sub(r"\s+", " ", text)
    return text if result.ok and text else None


def show_note(console: Console, note: str, title: str) -> None:
    """Print a note with a coloured left bar, typed out word by word."""
    width = max(console.width - 6, 30)
    console.print(Text.assemble(("  ▍ ", PAL["mauve"]), (f"🦜 {title}", Style(color=PAL["mauve"], bold=True))))
    type_it = console.is_terminal and not os.environ.get("LOOKOUT_NO_TYPE")
    for line in textwrap.wrap(note, width):
        console.print(Text("  ▍ ", style=PAL["mauve"]), end="")
        for word in line.split():
            console.print(Text(word + " ", style=Style(color=PAL["text"], italic=True)), end="")
            if type_it:
                time.sleep(0.03)
        console.print()
