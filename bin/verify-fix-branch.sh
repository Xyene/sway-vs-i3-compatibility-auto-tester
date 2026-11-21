#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ]; then
    echo "Usage: $0 <branch> <stem>" >&2
    exit 2
fi

BRANCH="$1"
STEM="$2"
RIG_DIR="${RIG_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
WT="$RIG_DIR/sway-fix-wt"
BUILD="/work/headless-test-rig/sway-fix-build"
INST="/work/headless-test-rig/sway-fix-install"
SWAY_ROOT_CONT="/rig/sway-fix-install/opt/sway-fix"
OUT_DIR="$RIG_DIR/artifacts/pr-videos"
mkdir -p "$OUT_DIR"

# 1. Checkout clean branch in isolated worktree (never main repo!)
git -C "$WT" checkout "$BRANCH" >/dev/null 2>&1
if [ -n "$(git -C "$WT" status --porcelain -uno)" ]; then
    echo "error: dirty tracked files in $WT on $BRANCH" >&2
    exit 1
fi
COMMIT="$(git -C "$WT" rev-parse --short HEAD)"
FULL_COMMIT="$(git -C "$WT" rev-parse HEAD)"
SUBJECT="$(git -C "$WT" log -1 --format=%s)"
DIFF_STAT="$(git -C "$WT" diff --stat master..HEAD | tr '\n' '|' | sed 's/|$//')"

# 2. Build & install
docker exec sway-dev meson compile -C "$BUILD" -j 16 >/dev/null
docker exec sway-dev env DESTDIR="$INST" meson install -C "$BUILD" --no-rebuild >/dev/null

# 3. Verify target test passes on Sway
TARGET_TAP="$OUT_DIR/${STEM}.sway-pass.tap"
set +e
docker exec -e SWAY_ROOT="$SWAY_ROOT_CONT" -e OUTDIR="/tmp" -e TESTNAME="${STEM%%-*}" \
    sway-test-rig /rig/bin/run-worker.sh "/rig/extra-tests/t/${STEM}.t" >"$TARGET_TAP" 2>&1
TARGET_RC=$?
set -e
if [ "$TARGET_RC" -ne 0 ]; then
    echo "TARGET TEST FAILED for $BRANCH ($STEM):" >&2
    cat "$TARGET_TAP" >&2 || true
    exit 1
fi

# 4. Run 10-test core regression battery on Sway
REG_TESTS=(
    145-flattening.t
    184-regress-float-split-resize.t
    190-scratchpad-diff-ws.t
    199-ipc-mode-event.t
    232-cmd-move-criteria.t
    240-focus-on-window-activation.t
    242-no-focus.t
    255-multiple-marks.t
    286-root-window-mouse-binding.t
    297-scroll-tabbed.t
)
REG_LIST_STR="${REG_TESTS[*]}"
REG_OUT="$(docker exec -e SWAY_ROOT="$SWAY_ROOT_CONT" -e REG_LIST="$REG_LIST_STR" sway-test-rig bash -c '
    printf "%s\n" $REG_LIST | xargs -P 5 -I{} bash -c '\''
        t="{}"
        if /rig/bin/run-worker.sh "/rig/vendor/i3/testcases/t/$t" >/dev/null 2>&1; then
            echo "PASS $t"
        else
            echo "FAIL $t"
        fi
    '\''
')"

# 5. Record passing lockstep video
SWAY_ROOT="$SWAY_ROOT_CONT" OUT_DIR="$OUT_DIR" NAME_SUFFIX="-pass-vs-i3" EXPECT_SWAY_PASS=1 \
    "$RIG_DIR/bin/record-extra-lockstep-host.sh" "${STEM}.t"

# 6. Write verify JSON
python3 - "$OUT_DIR/${STEM}-verify.json" "$OUT_DIR/${STEM}-pass-vs-i3.meta.json" \
    "$BRANCH" "$COMMIT" "$FULL_COMMIT" "$SUBJECT" "$DIFF_STAT" "$REG_OUT" <<'PY'
import json, pathlib, sys
verify_p, meta_p, branch, commit, full_commit, subject, diff_stat, reg_out = sys.argv[1:9]
meta = json.loads(pathlib.Path(meta_p).read_text())
reg_lines = [ln.strip() for ln in reg_out.splitlines() if ln.strip()]
reg_pass = sum(1 for ln in reg_lines if ln.startswith("PASS "))
reg_failed = [ln.split(" ", 1)[1] for ln in reg_lines if ln.startswith("FAIL ")]
obj = {
    "branch": branch,
    "commit": commit,
    "full_commit": full_commit,
    "subject": subject,
    "diff_stat": diff_stat.replace("|", "\n"),
    "target_pass": True,
    "regression_pass": reg_pass,
    "regression_total": len(reg_lines),
    "regression_failed": reg_failed,
    "video_meta": meta,
}
pathlib.Path(verify_p).write_text(json.dumps(obj, indent=2) + "\n")
print(f"VERIFIED {branch} @ {commit}: target=PASS reg={reg_pass}/{len(reg_lines)} failed={reg_failed} video=i3:{meta['i3_pass']}/{meta['i3_pass']+meta['i3_fail']},sway:{meta['sway_pass']}/{meta['sway_pass']+meta['sway_fail']}")
PY
