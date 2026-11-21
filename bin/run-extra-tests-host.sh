#!/usr/bin/env bash
set -euo pipefail

RIG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$RIG_DIR/artifacts/extra-tests"
JOBS="${JOBS:-6}"

mkdir -p "$OUT_DIR"
set +e
docker exec i3-ref rm -rf /tmp/i3-extra-out
docker exec -e MODE=i3 -e JOBS="$JOBS" -e OUT_DIR=/tmp/i3-extra-out i3-ref /rig/bin/run-extra-tests.sh "$@"
I3_RC=$?
docker cp i3-ref:/tmp/i3-extra-out/. "$OUT_DIR/"
docker exec i3-ref rm -rf /tmp/i3-extra-out
docker exec -e MODE=sway -e JOBS="$JOBS" sway-test-rig /rig/bin/run-extra-tests.sh "$@"
SWAY_RC=$?
set -e

python3 - "$OUT_DIR" <<'PY'
import sys, pathlib
out = pathlib.Path(sys.argv[1])
i3_rows = {}
for line in (out / "summary.i3.tsv").read_text().splitlines()[1:]:
    t, st, sec = line.split("\t")
    i3_rows[t] = (st, sec)
sway_rows = {}
for line in (out / "summary.sway.tsv").read_text().splitlines()[1:]:
    t, st, sec = line.split("\t")
    sway_rows[t] = (st, sec)

lines = ["test\ti3_status\tsway_status\ti3_sec\tsway_sec"]
total = confirmed = i3_fail = sway_pass = 0
for t in sorted(set(i3_rows) | set(sway_rows)):
    ist, isec = i3_rows.get(t, ("MISSING", "0"))
    sst, ssec = sway_rows.get(t, ("MISSING", "0"))
    total += 1
    if ist == "PASS" and sst == "FAIL":
        confirmed += 1
    if ist != "PASS":
        i3_fail += 1
    if sst == "PASS":
        sway_pass += 1
    lines.append(f"{t}\t{ist}\t{sst}\t{isec}\t{ssec}")
(out / "summary.tsv").write_text("\n".join(lines) + "\n")
print(f"Total: {total} | Confirmed (i3=PASS, Sway=FAIL): {confirmed} | i3=FAIL: {i3_fail} | Sway=PASS: {sway_pass}")
sys.exit(0 if confirmed == total and i3_fail == 0 and sway_pass == 0 else 1)
PY
