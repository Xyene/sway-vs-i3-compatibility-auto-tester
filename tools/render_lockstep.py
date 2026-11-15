#!/usr/bin/env python3
"""Composite Sway (left) and i3 (right) lockstep frames into MP4 + GIF."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

_TOOLS_DIR = str(Path(__file__).resolve().parent)
if _TOOLS_DIR not in sys.path:
    sys.path.insert(0, _TOOLS_DIR)

from lockstep.align import align_steps, load_run
from lockstep.compose import load_fonts, load_pane, render_frame


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sway-dir", required=True)
    ap.add_argument("--i3-dir", required=True)
    ap.add_argument("--test-name", required=True)
    ap.add_argument("--out-base", required=True)
    ap.add_argument("--fail-frame-out", default="")
    ap.add_argument("--open-sec", type=float, default=1.10)
    ap.add_argument("--cmd-sec", type=float, default=2.20)
    ap.add_argument("--pass-sec", type=float, default=1.50)
    ap.add_argument("--fail-sec", type=float, default=5.00)
    args = ap.parse_args()

    sway_steps = load_run(Path(args.sway_dir))
    i3_steps = load_run(Path(args.i3_dir))
    if not sway_steps or not i3_steps:
        print(f"error: missing steps (sway={len(sway_steps)}, i3={len(i3_steps)})", file=sys.stderr)
        return 1

    aligned = align_steps(sway_steps, i3_steps)
    print(f"Aligned {len(aligned)} steps (sway={len(sway_steps)}, i3={len(i3_steps)})")

    fonts = load_fonts()

    last_sway_path: Path | None = None
    last_i3_path: Path | None = None
    sway_pass = sway_fail = 0
    i3_pass = i3_fail = 0
    first_fail_saved = False

    failures: list[dict] = []
    t_cur = 0.0

    with tempfile.TemporaryDirectory(prefix="lockstep_comp_") as tmp:
        tmp_dir = Path(tmp)
        concat_lines = []
        last_comp: Path | None = None

        for idx, (s, r) in enumerate(aligned, 1):
            if s is not None:
                last_sway_path = s["frame_path"]
            if r is not None:
                last_i3_path = r["frame_path"]

            ref = s if s is not None else r
            assert ref is not None
            kind = ref["kind"]
            label = ref["label"]
            sway_ok = s["ok"] if s is not None else None
            i3_ok = r["ok"] if r is not None else None
            diag_lines = s["diag"] if s is not None else []

            if s is not None and s["kind"] == "assert" and s["ok"] is not None:
                if s["ok"]:
                    sway_pass += 1
                else:
                    sway_fail += 1
            if r is not None and r["kind"] == "assert" and r["ok"] is not None:
                if r["ok"]:
                    i3_pass += 1
                else:
                    i3_fail += 1

            if kind == "open":
                dur = args.open_sec
            elif kind == "cmd":
                dur = args.cmd_sec
            elif sway_ok is False:
                dur = args.fail_sec
            else:
                dur = args.pass_sec

            sway_img = load_pane(last_sway_path)
            i3_img = load_pane(last_i3_path)
            comp = render_frame(
                sway_img, i3_img, args.test_name, idx, len(aligned),
                kind, label, sway_ok, i3_ok, diag_lines,
                sway_pass, sway_fail, i3_pass, i3_fail, fonts
            )

            out_png = tmp_dir / f"comp_{idx:04d}.png"
            comp.save(out_png)
            last_comp = out_png

            if sway_ok is False:
                t_int = int(t_cur)
                failures.append({
                    "step_idx": idx,
                    "time_sec": round(t_cur, 2),
                    "timestamp_mss": f"{t_int // 60}:{t_int % 60:02d}",
                    "label": label,
                    "diag": diag_lines,
                })
                if args.fail_frame_out and not first_fail_saved:
                    comp.save(args.fail_frame_out)
                    first_fail_saved = True

            concat_lines.append(f"file '{out_png}'")
            concat_lines.append(f"duration {dur:.3f}")
            t_cur += dur

        if last_comp is not None:
            concat_lines.append(f"file '{last_comp}'")

        concat_path = tmp_dir / "concat.txt"
        concat_path.write_text("\n".join(concat_lines) + "\n", encoding="utf-8")

        mp4_out = f"{args.out_base}.mp4"
        gif_out = f"{args.out_base}.gif"

        subprocess.run([
            "ffmpeg", "-y", "-v", "error",
            "-f", "concat", "-safe", "0", "-i", str(concat_path),
            "-fps_mode", "cfr", "-r", "30",
            "-c:v", "libx264", "-preset", "fast", "-crf", "21", "-pix_fmt", "yuv420p",
            "-movflags", "+faststart",
            mp4_out,
        ], check=True)

        subprocess.run([
            "ffmpeg", "-y", "-v", "error",
            "-i", mp4_out,
            "-vf", "fps=2,scale=1280:-2:flags=lanczos,split[s0][s1];[s0]palettegen=stats_mode=diff[p];[s1][p]paletteuse",
            gif_out,
        ], check=True)

    meta_out = Path(f"{args.out_base}.meta.json")
    meta_out.write_text(json.dumps({
        "test_name": args.test_name,
        "total_steps": len(aligned),
        "duration_sec": round(t_cur, 2),
        "sway_pass": sway_pass,
        "sway_fail": sway_fail,
        "i3_pass": i3_pass,
        "i3_fail": i3_fail,
        "failures": failures,
    }, indent=2) + "\n", encoding="utf-8")

    return 0


if __name__ == "__main__":
    sys.exit(main())
