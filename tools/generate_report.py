#!/usr/bin/env python3
"""Generate a GitHub PR markdown report from triage, test results, and failure artifacts."""

import argparse
import csv
import json
from pathlib import Path
import re
import sys


def load_triage(triage_path: Path) -> tuple[dict[str, tuple[str, list[str]]], dict]:
    """Load triage.json and return (test_map, raw_triage)."""
    if not triage_path.is_file():
        return {}, {}
    data = json.loads(triage_path.read_text(encoding="utf-8"))
    test_map: dict[str, tuple[str, list[str]]] = {}
    for tier in ("tier1", "tier2", "tier3"):
        for item in data.get(tier, []):
            if isinstance(item, dict):
                name = item.get("test", "")
                reasons = item.get("reasons", [])
            else:
                name = str(item)
                reasons = []
            if name:
                test_map[name] = (tier, list(reasons))
    return test_map, data


def load_results(results_path: Path) -> list[dict]:
    """Load results.tsv rows."""
    if not results_path.is_file():
        return []
    rows = []
    with results_path.open("r", encoding="utf-8", newline="") as fh:
        reader = csv.DictReader(fh, delimiter="\t")
        if reader.fieldnames is None:
            return []
        for row in reader:
            test = (row.get("test") or "").strip()
            status = (row.get("status") or "").strip().upper()
            dur_raw = (row.get("duration_sec") or "0").strip()
            if not test:
                continue
            try:
                dur = float(dur_raw)
            except ValueError:
                dur = 0.0
            rows.append({"test": test, "status": status, "duration_sec": dur})
    return rows


def index_failure_artifacts(artifacts_dir: Path, test_names: list[str]) -> dict[str, dict[str, Path]]:
    """Map test basename -> {ext_key: Path} for *.gif, *.mp4, *.tap, *.events.tsv."""
    indexed: dict[str, dict[str, Path]] = {t: {} for t in test_names}
    if not artifacts_dir.is_dir():
        return indexed

    stem_to_test = {Path(t).stem: t for t in test_names}
    name_set = set(test_names)

    patterns = [
        ("events", "*.events.tsv"),
        ("gif", "*.gif"),
        ("mp4", "*.mp4"),
        ("tap", "*.tap"),
    ]

    for kind, glob_pat in patterns:
        for path in sorted(artifacts_dir.rglob(glob_pat)):
            if not path.is_file():
                continue
            matched_test = None
            candidates = [
                path.name,
                path.stem,
                path.name.removesuffix(".events.tsv"),
                path.parent.name,
            ]
            for cand in candidates:
                if cand in name_set:
                    matched_test = cand
                    break
                if cand in stem_to_test:
                    matched_test = stem_to_test[cand]
                    break
            if matched_test is None:
                for t in test_names:
                    stem = Path(t).stem
                    if path.name.startswith(stem + ".") or path.name.startswith(stem + "_"):
                        matched_test = t
                        break
            if matched_test is not None and kind not in indexed[matched_test]:
                indexed[matched_test][kind] = path

    return indexed


def extract_tap_excerpt(tap_path: Path, max_lines: int = 40) -> str:
    """Extract failing TAP lines and nearby diagnostics from a .tap file."""
    lines = tap_path.read_text(encoding="utf-8", errors="replace").splitlines()
    if not lines:
        return "(empty TAP output)"

    selected: list[str] = []
    i = 0
    while i < len(lines):
        line = lines[i]
        if re.match(r"^(?:not ok\b|Bail out!)", line):
            selected.append(line)
            j = i + 1
            while j < len(lines) and (lines[j].startswith("#") or lines[j].startswith("  ")):
                selected.append(lines[j])
                j += 1
            i = j
            continue
        i += 1

    if not selected:
        selected = lines[-min(25, len(lines)):]

    if len(selected) > max_lines:
        omitted = len(selected) - max_lines
        selected = selected[:max_lines] + [f"... ({omitted} more lines truncated)"]
    return "\n".join(selected)


def summarize_events(events_path: Path) -> str:
    """Return a compact summary of a .events.tsv log."""
    lines = [l for l in events_path.read_text(encoding="utf-8", errors="replace").splitlines() if l.strip()]
    if not lines:
        return "0 events"
    count = len(lines) - 1 if lines[0].lower().startswith(("ts", "time", "t_")) else len(lines)
    return f"{max(0, count)} recorded event(s)"


def rel_link(target: Path, base_dir: Path) -> str:
    try:
        return target.relative_to(base_dir).as_posix()
    except ValueError:
        return target.as_posix()


def format_tier_label(tier: str) -> str:
    return {
        "tier1": "Tier 1 (IPC/Core)",
        "tier2": "Tier 2 (Shimmed)",
        "tier3": "Tier 3 (X11 Skip)",
    }.get(tier, "Unknown")


def generate_markdown(triage_path: Path, results_path: Path, artifacts_dir: Path, out_path: Path) -> str:
    test_map, triage_data = load_triage(triage_path)
    results = load_results(results_path)

    passed = [r for r in results if r["status"] == "PASS"]
    failed = [r for r in results if r["status"] != "PASS"]
    skipped = triage_data.get("tier3", [])

    total_ran = len(results)
    pass_count = len(passed)
    fail_count = len(failed)
    skip_count = len(skipped)
    total_all = triage_data.get("total") or (total_ran + skip_count)
    pass_rate = (100.0 * pass_count / total_ran) if total_ran else 0.0
    total_duration = sum(r["duration_sec"] for r in results)

    tier_stats: dict[str, dict[str, int]] = {
        "tier1": {"pass": 0, "fail": 0},
        "tier2": {"pass": 0, "fail": 0},
    }
    for r in results:
        tier, _ = test_map.get(r["test"], ("tier1", []))
        if tier not in tier_stats:
            tier_stats[tier] = {"pass": 0, "fail": 0}
        bucket = "pass" if r["status"] == "PASS" else "fail"
        tier_stats[tier][bucket] += 1

    fail_names = [r["test"] for r in failed]
    artifacts_by_test = index_failure_artifacts(artifacts_dir, fail_names)
    base_dir = out_path.parent

    status_label = "PASS" if fail_count == 0 and total_ran > 0 else ("FAIL" if fail_count > 0 else "NO_RESULTS")
    badge_color = "brightgreen" if status_label == "PASS" else ("red" if status_label == "FAIL" else "lightgrey")

    lines: list[str] = [
        "# Headless Sway i3 Test Suite Report",
        "",
        f"![status](https://img.shields.io/badge/suite-{pass_count}%20passed%20%7C%20{fail_count}%20failed%20%7C%20{skip_count}%20skipped-{badge_color})",
        "",
        "## Summary",
        "",
        "| Metric | Count | Notes |",
        "| --- | ---: | --- |",
        f"| **Passed** | {pass_count} | {pass_rate:.1f}% of {total_ran} executed |",
        f"| **Failed** | {fail_count} | Recorded in `artifacts/failures/` |",
        f"| **Skipped (X11-only)** | {skip_count} | From `manifests/skip-x11.txt` |",
        f"| **Total Corpus** | {total_all} | Total elapsed: {total_duration:.2f}s |",
        "",
        "### Breakdown by Triage Tier",
        "",
        "| Tier | Passed | Failed | Skipped | Total |",
        "| --- | ---: | ---: | ---: | ---: |",
        f"| Tier 1 (Portable IPC/Core) | {tier_stats['tier1']['pass']} | {tier_stats['tier1']['fail']} | 0 | {tier_stats['tier1']['pass'] + tier_stats['tier1']['fail']} |",
        f"| Tier 2 (Input/Layout Shims) | {tier_stats['tier2']['pass']} | {tier_stats['tier2']['fail']} | 0 | {tier_stats['tier2']['pass'] + tier_stats['tier2']['fail']} |",
        f"| Tier 3 (X11-only) | 0 | 0 | {skip_count} | {skip_count} |",
        "",
    ]

    if failed:
        lines.extend([
            f"## Failures ({fail_count})",
            "",
            "| Test | Tier | Duration | Artifacts |",
            "| --- | --- | ---: | --- |",
        ])
        for r in failed:
            tname = r["test"]
            tier, _ = test_map.get(tname, ("unknown", []))
            arts = artifacts_by_test.get(tname, {})
            links = []
            for kind, label in (("gif", "GIF"), ("mp4", "MP4"), ("tap", "TAP"), ("events", "Events")):
                if kind in arts:
                    links.append(f"[{label}]({rel_link(arts[kind], base_dir)})")
            art_col = ", ".join(links) if links else "none"
            lines.append(f"| `{tname}` | {format_tier_label(tier)} | {r['duration_sec']:.2f}s | {art_col} |")
        lines.append("")

        for r in failed:
            tname = r["test"]
            tier, reasons = test_map.get(tname, ("unknown", []))
            arts = artifacts_by_test.get(tname, {})
            reason_str = f" — shims: {', '.join(reasons)}" if reasons else ""
            lines.extend([
                "<details>",
                f"<summary><code>{tname}</code> ({format_tier_label(tier)}, {r['duration_sec']:.2f}s{reason_str})</summary>",
                "",
            ])
            if "gif" in arts:
                gif_rel = rel_link(arts["gif"], base_dir)
                lines.extend([f"![{tname} failure preview]({gif_rel})", ""])

            artifact_links = []
            if "mp4" in arts:
                artifact_links.append(f"[Video (.mp4)]({rel_link(arts['mp4'], base_dir)})")
            if "events" in arts:
                ev_rel = rel_link(arts["events"], base_dir)
                artifact_links.append(f"[Events (.events.tsv)]({ev_rel}) ({summarize_events(arts['events'])})")
            if "tap" in arts:
                artifact_links.append(f"[Full TAP log]({rel_link(arts['tap'], base_dir)})")
            if artifact_links:
                lines.extend(["**Artifacts:** " + " | ".join(artifact_links), ""])

            if "tap" in arts:
                excerpt = extract_tap_excerpt(arts["tap"])
                lines.extend([
                    "**Failing TAP excerpt:**",
                    "```tap",
                    excerpt,
                    "```",
                    "",
                ])
            lines.extend(["</details>", ""])
    else:
        lines.extend(["## Failures (0)", "", "All executed tests passed.", ""])

    if passed:
        lines.extend([
            "<details>",
            f"<summary>Passing Tests ({pass_count})</summary>",
            "",
            "| Test | Tier | Duration |",
            "| --- | --- | ---: |",
        ])
        for r in passed:
            tier, _ = test_map.get(r["test"], ("unknown", []))
            lines.append(f"| `{r['test']}` | {format_tier_label(tier)} | {r['duration_sec']:.2f}s |")
        lines.extend(["", "</details>", ""])

    if skipped:
        lines.extend([
            "<details>",
            f"<summary>Skipped X11-only Tests ({skip_count})</summary>",
            "",
            "| Test | Match Reasons |",
            "| --- | --- |",
        ])
        for item in skipped:
            if isinstance(item, dict):
                tname = item.get("test", "")
                reasons = ", ".join(item.get("reasons", []))
            else:
                tname = str(item)
                reasons = ""
            lines.append(f"| `{tname}` | {reasons} |")
        lines.extend(["", "</details>", ""])

    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate GitHub PR markdown report for sway-test-rig.")
    parser.add_argument("--triage", default="/rig/manifests/triage.json", help="Path to triage.json")
    parser.add_argument("--results", default="/rig/artifacts/results.tsv", help="Path to results.tsv")
    parser.add_argument("--artifacts-dir", default="/rig/artifacts", help="Path to artifacts directory")
    parser.add_argument("--out", default="/rig/artifacts/pr-report.md", help="Output markdown report path")
    args = parser.parse_args()

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    md = generate_markdown(Path(args.triage), Path(args.results), Path(args.artifacts_dir), out_path)
    out_path.write_text(md, encoding="utf-8")
    print(f"Wrote {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
