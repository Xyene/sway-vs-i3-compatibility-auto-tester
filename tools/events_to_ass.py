#!/usr/bin/env python3
"""Convert a Sway test event log (events.tsv) into a styled ASS subtitle file."""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import sys

KEYBOARD_DURATION_SEC = 0.45
MOUSE_DURATION_SEC = 0.90
SIMULTANEOUS_THRESHOLD_SEC = 0.08
MIN_DURATION_SEC = 0.02

MOUSE_RE = re.compile(r"\b(click|scroll|wheel|button)\b", re.IGNORECASE)


def format_ass_time(seconds: float) -> str:
    """Format seconds as H:MM:SS.cc (ASS centisecond timestamp)."""
    total_cs = max(0, int(round(seconds * 100.0)))
    cs = total_cs % 100
    total_s = total_cs // 100
    sec = total_s % 60
    total_m = total_s // 60
    minute = total_m % 60
    hour = total_m // 60
    return f"{hour}:{minute:02d}:{sec:02d}.{cs:02d}"


def escape_ass_text(text: str) -> str:
    """Escape ASS override braces, backslash sequences, and control whitespace."""
    cleaned = text.replace("\r", " ").replace("\n", " ").replace("\t", " ")
    # Prevent \n, \N, \h from being parsed as ASS escapes by inserting U+200B after backslash.
    cleaned = cleaned.replace("\\", "\\\u200b")
    cleaned = cleaned.replace("{", r"\{")
    cleaned = cleaned.replace("}", r"\}")
    return cleaned


def infer_duration(label: str, third_col: str | None) -> float:
    """Determine HUD display duration from optional 3rd column or event label."""
    if third_col is not None:
        col = third_col.strip()
        if col:
            try:
                val = float(col)
                if val > 0:
                    return val
            except ValueError:
                pass
            low = col.lower()
            if low in {"mouse", "click", "scroll", "pointer", "button"}:
                return MOUSE_DURATION_SEC
            if low in {"key", "keyboard"}:
                return KEYBOARD_DURATION_SEC
    if MOUSE_RE.search(label):
        return MOUSE_DURATION_SEC
    return KEYBOARD_DURATION_SEC


def parse_events(events_path: Path) -> list[tuple[float, str, float]]:
    """Parse <timestamp_sec>\\t<label>[\\t<kind_or_duration>] lines from events.tsv."""
    if not events_path.is_file():
        return []

    raw_text = events_path.read_text(encoding="utf-8", errors="replace")
    parsed: list[tuple[float, int, str, float]] = []

    for idx, raw_line in enumerate(raw_text.splitlines()):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        parts = raw_line.split("\t")
        if len(parts) < 2:
            continue
        ts_str = parts[0].strip()
        label = parts[1].strip()
        if not label:
            continue
        try:
            ts = float(ts_str)
        except ValueError:
            # Gracefully skip header lines (e.g. "ts\tlabel" or "time\tevent").
            continue
        if ts < 0.0:
            ts = 0.0
        third = parts[2] if len(parts) >= 3 else None
        dur = infer_duration(label, third)
        parsed.append((ts, idx, label, dur))

    parsed.sort(key=lambda item: (item[0], item[1]))
    return [(ts, label, dur) for ts, _, label, dur in parsed]


def resolve_timings(events: list[tuple[float, str, float]]) -> list[tuple[float, float, str]]:
    """Clamp sequential overlapping events while allowing simultaneous bursts to stack."""
    resolved: list[tuple[float, float, str]] = []
    n = len(events)
    for i, (start, label, dur) in enumerate(events):
        end = start + dur
        for j in range(i + 1, n):
            next_start = events[j][0]
            if next_start - start >= SIMULTANEOUS_THRESHOLD_SEC:
                if end > next_start:
                    end = max(start + MIN_DURATION_SEC, next_start)
                break
        if end < start + MIN_DURATION_SEC:
            end = start + MIN_DURATION_SEC
        resolved.append((start, end, label))
    return resolved


def build_ass(events: list[tuple[float, float, str]], width: int, height: int) -> str:
    """Build complete ASS subtitle document content."""
    scale = min(width / 1280.0, height / 720.0)
    fontsize = max(14, int(round(28 * scale)))
    outline = max(4, int(round(8 * scale)))
    margin_v = max(12, int(round(28 * scale)))
    margin_lr = max(10, int(round(20 * scale)))

    lines = [
        "[Script Info]",
        "Title: Sway Test Input HUD",
        "ScriptType: v4.00+",
        f"PlayResX: {width}",
        f"PlayResY: {height}",
        "WrapStyle: 0",
        "ScaledBorderAndShadow: yes",
        "Collisions: Normal",
        "",
        "[V4+ Styles]",
        (
            "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, "
            "OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, "
            "ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, "
            "Alignment, MarginL, MarginR, MarginV, Encoding"
        ),
        (
            f"Style: Default,DejaVu Sans Mono,{fontsize},"
            f"&H00FFFFFF,&H000000FF,&H80000000,&H80000000,"
            f"-1,0,0,0,100,100,0,0,3,{outline},0,2,{margin_lr},{margin_lr},{margin_v},1"
        ),
        "",
        "[Events]",
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
    ]

    for start, end, label in events:
        start_cs = int(round(start * 100.0))
        end_cs = int(round(end * 100.0))
        if end_cs <= start_cs:
            end_cs = start_cs + 2
        dur_ms = (end_cs - start_cs) * 10
        if dur_ms < 180:
            fade_in = max(10, dur_ms // 3)
            fade_out = max(10, dur_ms // 3)
        else:
            fade_in = 50
            fade_out = 100
        start_str = format_ass_time(start_cs / 100.0)
        end_str = format_ass_time(end_cs / 100.0)
        escaped = escape_ass_text(label)
        lines.append(
            f"Dialogue: 0,{start_str},{end_str},Default,,0,0,0,,{{\\fad({fade_in},{fade_out})}}{escaped}"
        )

    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Convert events.tsv (<timestamp_sec>\\t<label>) to a styled .ass subtitle file."
    )
    parser.add_argument("events_tsv", help="Input events TSV path")
    parser.add_argument("output_ass", help="Output ASS subtitle path")
    parser.add_argument("--width", type=int, default=1280, help="Video width in pixels (default: 1280)")
    parser.add_argument("--height", type=int, default=720, help="Video height in pixels (default: 720)")
    args = parser.parse_args(argv)

    width = max(160, args.width)
    height = max(120, args.height)

    events = parse_events(Path(args.events_tsv))
    resolved = resolve_timings(events)
    ass_content = build_ass(resolved, width, height)

    out_path = Path(args.output_ass)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(ass_content, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
