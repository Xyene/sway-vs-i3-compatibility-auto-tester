#!/usr/bin/env python3
"""Classify upstream i3 Perl tests into portable, shim-needed, and X11-only tiers."""

import argparse
from collections import Counter
import json
from pathlib import Path
import re
import sys

# Tier 3: X11-only tests that cannot meaningfully run under headless Sway/XWayland
# without X11 root-window properties, i3 restart, i3bar, i3-nagbar, or layout restore.
TIER3_RULES = [
    ("_NET_CLIENT_LIST", re.compile(r"\b_NET_CLIENT_LIST\b")),
    ("_NET_CURRENT_DESKTOP", re.compile(r"\b_NET_CURRENT_DESKTOP\b")),
    ("_NET_WM_STRUT", re.compile(r"\b_NET_WM_STRUT(?:_PARTIAL)?\b")),
    ("append_layout", re.compile(r"\bappend_layout\b")),
    (
        "cmd_restart",
        re.compile(
            r"""(?:cmd(?:_nosync)?\s*\(?\s*['"]restart['"]|->command\s*\(\s*['"]restart['"]\s*\))"""
        ),
    ),
    ("i3-nagbar", re.compile(r"\bi3-nagbar\b")),
    ("i3bar", re.compile(r"\bi3bar\b")),
    ("shm_log", re.compile(r"\b(?:shm_?log|i3-dump-log)\b")),
    ("win_parent", re.compile(r"\$win->parent\b")),
    ("override_redirect", re.compile(r"\boverride_redirect\b")),
    ("force_xinerama", re.compile(r"\bforce_xinerama\b")),
    ("inject_randr15", re.compile(r"\binject_randr15\b")),
]

# Tier 2: Tests requiring input, fake-output, or X11 window shims.
TIER2_RULES = [
    ("xtest_", re.compile(r"\bxtest_\w+")),
    ("test_fake_input", re.compile(r"\btest_fake_input\b")),
    ("fake_outputs", re.compile(r"\bfake_outputs\b")),
    ("fake-", re.compile(r"""(?:^|[\s'"])fake-[\w-]+""")),
    ("X11::XCB", re.compile(r"\bX11::XCB\b")),
    ("open_window", re.compile(r"\bopen_(?:floating_)?window\b")),
]

_POD_START_RE = re.compile(r"^=(?:pod|head\d*|over|item|back|begin|for|encoding)\b")
_POD_END_RE = re.compile(r"^=cut\b")
_COMMENT_LINE_RE = re.compile(r"^\s*#")


def strip_comments_and_pod(source: str) -> str:
    """Strip Perl POD documentation blocks and full-line # comments."""
    lines = []
    in_pod = False
    for line in source.splitlines():
        if _POD_START_RE.match(line):
            in_pod = True
            continue
        if in_pod:
            if _POD_END_RE.match(line):
                in_pod = False
            continue
        if _COMMENT_LINE_RE.match(line):
            continue
        lines.append(line)
    return "\n".join(lines)


def classify_file(path: Path) -> tuple[str, list[str]]:
    """Return (tier, matched_reasons) for a single .t file."""
    raw = path.read_text(encoding="utf-8", errors="replace")
    code = strip_comments_and_pod(raw)

    t3_reasons = [name for name, pat in TIER3_RULES if pat.search(code)]
    if t3_reasons:
        return "tier3", t3_reasons

    t2_reasons = [name for name, pat in TIER2_RULES if pat.search(code)]
    if t2_reasons:
        return "tier2", t2_reasons

    return "tier1", []


def classify_directory(tests_dir: Path, out_dir: Path) -> dict:
    """Scan tests_dir/*.t, write skip-x11.txt and triage.json, and return summary."""
    test_files = sorted(tests_dir.glob("*.t"))
    tiers: dict[str, list[dict]] = {"tier1": [], "tier2": [], "tier3": []}

    for test_path in test_files:
        tier, reasons = classify_file(test_path)
        tiers[tier].append({"test": test_path.name, "reasons": reasons})

    out_dir.mkdir(parents=True, exist_ok=True)

    skip_path = out_dir / "skip-x11.txt"
    skip_lines = [entry["test"] for entry in tiers["tier3"]]
    skip_path.write_text(("\n".join(skip_lines) + "\n") if skip_lines else "", encoding="utf-8")

    triage = {
        "tests_dir": str(tests_dir),
        "total": len(test_files),
        "counts": {
            "tier1": len(tiers["tier1"]),
            "tier2": len(tiers["tier2"]),
            "tier3": len(tiers["tier3"]),
        },
        "tier1": tiers["tier1"],
        "tier2": tiers["tier2"],
        "tier3": tiers["tier3"],
    }
    triage_path = out_dir / "triage.json"
    triage_path.write_text(json.dumps(triage, indent=2) + "\n", encoding="utf-8")
    return triage


def print_summary(triage: dict, out_dir: Path) -> None:
    total = triage["total"]
    counts = triage["counts"]
    print(f"Classified {total} tests in {triage['tests_dir']}:")
    for key, label in [
        ("tier1", "Tier 1 (portable IPC/core)"),
        ("tier2", "Tier 2 (needs input/layout shims)"),
        ("tier3", "Tier 3 (X11-only, skipped)"),
    ]:
        n = counts[key]
        pct = (100.0 * n / total) if total else 0.0
        print(f"  {label:36s} {n:4d} ({pct:5.1f}%)")
        if key in ("tier2", "tier3") and triage[key]:
            reason_counts = Counter(r for item in triage[key] for r in item["reasons"])
            breakdown = ", ".join(f"{r}={c}" for r, c in reason_counts.most_common())
            print(f"    reasons: {breakdown}")

    print(f"Wrote {out_dir / 'skip-x11.txt'}")
    print(f"Wrote {out_dir / 'triage.json'}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Classify i3 .t tests into Tier 1/2/3.")
    parser.add_argument(
        "tests_dir",
        nargs="?",
        default="/rig/vendor/i3/testcases/t",
        help="Directory containing *.t test files (default: /rig/vendor/i3/testcases/t)",
    )
    parser.add_argument(
        "--out-dir",
        default="/rig/manifests",
        help="Output directory for skip-x11.txt and triage.json (default: /rig/manifests)",
    )
    args = parser.parse_args()

    tests_dir = Path(args.tests_dir)
    if not tests_dir.is_dir():
        print(f"error: tests_dir does not exist: {tests_dir}", file=sys.stderr)
        return 2

    out_dir = Path(args.out_dir)
    triage = classify_directory(tests_dir, out_dir)
    print_summary(triage, out_dir)
    return 0


if __name__ == "__main__":
    sys.exit(main())
