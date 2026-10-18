#!/usr/bin/env bash
set -u

if [ "$#" -lt 1 ] || [ -z "${1:-}" ]; then
    echo "Usage: $0 <test_file>" >&2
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

TEST_BASENAME="$(basename "$TEST_FILE")"

XDG_RUNTIME_DIR="$(mktemp -d /tmp/sway-rig-XXXXXX)"
chmod 700 "$XDG_RUNTIME_DIR"
export XDG_RUNTIME_DIR
export SWAY_RIG_WORKER_ID="${XDG_RUNTIME_DIR}"
export SWAY_RIG_TMPDIR="${XDG_RUNTIME_DIR}"
export OUTDIR="${OUTDIR:-$XDG_RUNTIME_DIR}"
export TESTNAME="${TESTNAME:-$TEST_BASENAME}"

unset WAYLAND_DISPLAY SWAYSOCK DISPLAY I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START

export SWAY_ROOT="${SWAY_ROOT:-/work/artifacts/opt/sway-dev}"
if [ -z "${SWAY_XTEST_SHIM:-}" ]; then
    if [ -x "$RIG_DIR/bin/sway-xtest-shim" ]; then
        SWAY_XTEST_SHIM="$RIG_DIR/bin/sway-xtest-shim"
    else
        SWAY_XTEST_SHIM="/rig/bin/sway-xtest-shim"
    fi
fi
export SWAY_XTEST_SHIM

if [ -z "${I3_TEST_LIB:-}" ]; then
    if [ -d "$RIG_DIR/build/i3-test-lib" ]; then
        I3_TEST_LIB="$RIG_DIR/build/i3-test-lib"
    else
        I3_TEST_LIB="/rig/build/i3-test-lib"
    fi
fi
export I3_TEST_LIB

if [[ ":${PERL5LIB:-}:" != *":$RIG_DIR/lib:"* ]]; then
    export PERL5LIB="$RIG_DIR/lib:$I3_TEST_LIB${PERL5LIB:+:$PERL5LIB}"
fi

CHILD_PID=""

cleanup() {
    local saved_rc=$?
    trap - EXIT INT TERM

    terminate_worker_tree "$CHILD_PID" \
        "XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR}" \
        "SWAY_RIG_WORKER_ID=${SWAY_RIG_WORKER_ID}"

    rm -rf "$XDG_RUNTIME_DIR"
    return "$saved_rc"
}

trap cleanup EXIT INT TERM

START_NS="$(date +%s%N)"

timeout --kill-after=5s "${TEST_TIMEOUT:-60s}" prove -Q "$TEST_FILE" &
CHILD_PID=$!
wait "$CHILD_PID"
RC=$?
CHILD_PID=""

END_NS="$(date +%s%N)"
ELAPSED="$(awk -v s="$START_NS" -v e="$END_NS" 'BEGIN { printf "%.2f", (e - s) / 1000000000 }')"

if [ "$RC" -eq 0 ]; then
    STATUS="PASS"
else
    STATUS="FAIL"
fi

if [ -n "${RESULTS_TSV:-}" ]; then
    mkdir -p "$(dirname "$RESULTS_TSV")"
    (
        flock -x 200
        printf '%s\t%s\t%s\n' "$TEST_BASENAME" "$STATUS" "$ELAPSED" >> "$RESULTS_TSV"
    ) 200>"${RESULTS_TSV}.lock"
fi

if [ "$RC" -ne 0 ] && [ -n "${FAIL_QUEUE:-}" ]; then
    mkdir -p "$(dirname "$FAIL_QUEUE")"
    (
        flock -x 200
        printf '%s\n' "$TEST_FILE" >> "$FAIL_QUEUE"
    ) 200>"${FAIL_QUEUE}.lock"
fi

if [ "$RC" -eq 255 ]; then
    exit 1
fi
exit "$RC"
