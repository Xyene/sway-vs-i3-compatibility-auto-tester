#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 1 ] || [ -z "${1:-}" ]; then
    echo "Usage: $0 <test_file> [output_dir]" >&2
    exit 2
fi

TEST_FILE="$1"
if [ ! -f "$TEST_FILE" ]; then
    echo "error: test file not found: $TEST_FILE" >&2
    exit 2
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RIG_DIR="${RIG_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# shellcheck source=lib/proc-cleanup.sh
source "$SCRIPT_DIR/lib/proc-cleanup.sh"

OUT_DIR="${2:-$RIG_DIR/artifacts/failures}"
mkdir -p "$OUT_DIR"

TEST_BASENAME="$(basename "$TEST_FILE")"
NAME="${TEST_BASENAME%.*}"

WORKDIR="$(mktemp -d /tmp/sway-lockstep-XXXXXX)"
chmod 700 "$WORKDIR"
mkdir -p "$WORKDIR/sway" "$WORKDIR/i3" "$WORKDIR/rt_sway" "$WORKDIR/rt_i3"

XVFB_PID=""

cleanup() {
    local saved_rc=$?
    trap - EXIT INT TERM
    if [ -n "$XVFB_PID" ]; then
        kill -TERM "$XVFB_PID" 2>/dev/null || true
        sleep 0.1
        kill -KILL "$XVFB_PID" 2>/dev/null || true
        wait "$XVFB_PID" 2>/dev/null || true
    fi
    kill_env_procs TERM "SWAY_RIG_WORKER_ID=${WORKDIR}"
    sleep 0.1
    kill_env_procs KILL "SWAY_RIG_WORKER_ID=${WORKDIR}"
    rm -rf "$WORKDIR"
    return "$saved_rc"
}
trap cleanup EXIT INT TERM

if [ -z "${SWAY_XTEST_SHIM:-}" ]; then
    if [ -x "$RIG_DIR/bin/sway-xtest-shim" ]; then
        SWAY_XTEST_SHIM="$RIG_DIR/bin/sway-xtest-shim"
    else
        SWAY_XTEST_SHIM="/rig/bin/sway-xtest-shim"
    fi
fi
if [ -z "${I3_TEST_LIB:-}" ]; then
    if [ -d "$RIG_DIR/build/i3-test-lib" ]; then
        I3_TEST_LIB="$RIG_DIR/build/i3-test-lib"
    else
        I3_TEST_LIB="/rig/build/i3-test-lib"
    fi
fi

# 1. Run Sway capture pass
(
    export XDG_RUNTIME_DIR="$WORKDIR/rt_sway"
    export SWAY_RIG_WORKER_ID="$WORKDIR"
    export SWAY_RIG_TMPDIR="$WORKDIR/rt_sway"
    export OUTDIR="$WORKDIR/rt_sway"
    export TESTNAME="$TEST_BASENAME"
    export SWAY_ROOT="${SWAY_ROOT:-/work/artifacts/opt/sway-dev}"
    export SWAY_XTEST_SHIM
    export I3_TEST_LIB
    export PERL5LIB="$RIG_DIR/lib:$RIG_DIR/lib-common:$I3_TEST_LIB"
    export LOCKSTEP_DIR="$WORKDIR/sway"
    export LOCKSTEP_BACKEND="sway"
    unset WAYLAND_DISPLAY SWAYSOCK DISPLAY I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START
    timeout --kill-after=5s "${LOCKSTEP_TIMEOUT:-120s}" perl "$TEST_FILE" > "$OUT_DIR/${NAME}-vs-i3.sway.tap" 2>&1 || true
)

# 2. Pick a free X display for Xvfb and run reference i3 capture pass
DISP_NUM=""
for n in $(seq 50 99); do
    if [ ! -e "/tmp/.X${n}-lock" ] && [ ! -S "/tmp/.X11-unix/X${n}" ]; then
        DISP_NUM="$n"
        break
    fi
done
if [ -z "$DISP_NUM" ]; then
    echo "error: no free X display number found" >&2
    exit 1
fi

Xvfb ":${DISP_NUM}" -screen 0 1280x720x24 -nolisten tcp > "$WORKDIR/xvfb.log" 2>&1 &
XVFB_PID=$!

for _ in $(seq 1 50); do
    if [ -S "/tmp/.X11-unix/X${DISP_NUM}" ]; then
        break
    fi
    sleep 0.05
done

(
    export DISPLAY=":${DISP_NUM}"
    export XDG_RUNTIME_DIR="$WORKDIR/rt_i3"
    export SWAY_RIG_WORKER_ID="$WORKDIR"
    export SWAY_RIG_TMPDIR="$WORKDIR/rt_i3"
    export OUTDIR="$WORKDIR/rt_i3"
    export TESTNAME="$TEST_BASENAME"
    export I3_TEST_LIB
    export I3_REF_BIN="/usr/bin/i3"
    export PERL5LIB="$RIG_DIR/lib-i3:$RIG_DIR/lib-common:$I3_TEST_LIB"
    export LOCKSTEP_DIR="$WORKDIR/i3"
    export LOCKSTEP_BACKEND="i3"
    unset WAYLAND_DISPLAY SWAYSOCK I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START
    timeout --kill-after=5s "${LOCKSTEP_TIMEOUT:-120s}" perl "$TEST_FILE" > "$OUT_DIR/${NAME}-vs-i3.i3.tap" 2>&1 || true
)

if [ -n "$XVFB_PID" ]; then
    kill -TERM "$XVFB_PID" 2>/dev/null || true
    wait "$XVFB_PID" 2>/dev/null || true
    XVFB_PID=""
fi

python3 "$RIG_DIR/tools/render_lockstep.py" \
    --sway-dir "$WORKDIR/sway" \
    --i3-dir "$WORKDIR/i3" \
    --test-name "$TEST_BASENAME" \
    --out-base "$OUT_DIR/${NAME}-vs-i3" \
    --fail-frame-out "$OUT_DIR/${NAME}-vs-i3.fail.png"

echo "Wrote $OUT_DIR/${NAME}-vs-i3.mp4 and $OUT_DIR/${NAME}-vs-i3.gif"
