from __future__ import annotations

from difflib import SequenceMatcher
import json
from pathlib import Path
import re


def load_run(run_dir: Path) -> list[dict]:
    steps_path = run_dir / "steps.jsonl"
    if not steps_path.is_file():
        return []
    steps: list[dict] = []
    by_idx: dict[int, dict] = {}
    for line in steps_path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if not line:
            continue
        obj = json.loads(line)
        obj["diag"] = []
        obj["frame_path"] = run_dir / obj["frame"]
        steps.append(obj)
        by_idx[obj["idx"]] = obj

    diag_path = run_dir / "diag.jsonl"
    if diag_path.is_file():
        for line in diag_path.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line:
                continue
            d = json.loads(line)
            target = by_idx.get(d.get("idx"))
            if target is not None and d.get("line"):
                target["diag"].append(d["line"])
    return steps


def align_steps(sway_steps: list[dict], i3_steps: list[dict]) -> list[tuple[dict | None, dict | None]]:
    def norm_key(step: dict) -> tuple[str, str]:
        lbl = step["label"]
        lbl = re.sub(r"\bWindow \d+", "Window #", lbl)
        lbl = re.sub(r'(\b(?:con_)?id=)"?\d+"?', r"\1#", lbl)
        return (step["kind"], lbl)

    s_keys = [norm_key(s) for s in sway_steps]
    i_keys = [norm_key(s) for s in i3_steps]
    sm = SequenceMatcher(None, s_keys, i_keys, autojunk=False)
    aligned: list[tuple[dict | None, dict | None]] = []
    for tag, i1, i2, j1, j2 in sm.get_opcodes():
        if tag == "equal":
            for k in range(i2 - i1):
                aligned.append((sway_steps[i1 + k], i3_steps[j1 + k]))
        elif tag == "replace":
            n = max(i2 - i1, j2 - j1)
            for k in range(n):
                s = sway_steps[i1 + k] if i1 + k < i2 else None
                r = i3_steps[j1 + k] if j1 + k < j2 else None
                aligned.append((s, r))
        elif tag == "delete":
            for k in range(i1, i2):
                aligned.append((sway_steps[k], None))
        elif tag == "insert":
            for k in range(j1, j2):
                aligned.append((None, i3_steps[k]))
    return aligned
