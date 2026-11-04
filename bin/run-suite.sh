#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RIG_DIR="${RIG_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
TESTS_DIR="${1:-$RIG_DIR/vendor/i3/testcases/t}"
MANIFESTS_DIR="${MANIFESTS_DIR:-$RIG_DIR/manifests}"
ARTIFACTS_DIR="${ARTIFACTS_DIR:-$RIG_DIR/artifacts}"

if [ ! -d "$TESTS_DIR" ]; then
    echo "error: tests directory not found: $TESTS_DIR" >&2
    exit 2
fi

JOBS="${JOBS:-1}"
if [ "$JOBS" -lt 1 ] 2>/dev/null; then
    JOBS=1
fi

RECORD_JOBS="${RECORD_JOBS:-1}"
if [ "$RECORD_JOBS" -lt 1 ] 2>/dev/null; then
    RECORD_JOBS=1
elif [ "$RECORD_JOBS" -gt 4 ]; then
    RECORD_JOBS=4
fi

export SWAY_ROOT="${SWAY_ROOT:-/work/artifacts/opt/sway-dev}"
export SWAY_XTEST_SHIM="${SWAY_XTEST_SHIM:-$RIG_DIR/bin/sway-xtest-shim}"
export I3_TEST_LIB="${I3_TEST_LIB:-$RIG_DIR/build/i3-test-lib}"
if [[ ":${PERL5LIB:-}:" != *":$RIG_DIR/lib:$I3_TEST_LIB:"* ]]; then
    export PERL5LIB="$RIG_DIR/lib:$I3_TEST_LIB${PERL5LIB:+:$PERL5LIB}"
fi

SKIP_LIST="$MANIFESTS_DIR/skip-x11.txt"
TRIAGE_JSON="$MANIFESTS_DIR/triage.json"
if [ ! -f "$SKIP_LIST" ] || [ ! -f "$TRIAGE_JSON" ]; then
    python3 "$RIG_DIR/tools/classify_tests.py" "$TESTS_DIR" --out-dir "$MANIFESTS_DIR"
fi

mkdir -p "$ARTIFACTS_DIR" "$ARTIFACTS_DIR/failures"
export ARTIFACTS_DIR
export FAILURES_DIR="$ARTIFACTS_DIR/failures"
export RESULTS_TSV="$ARTIFACTS_DIR/results.tsv"
export FAIL_QUEUE="$ARTIFACTS_DIR/fail_queue.txt"

printf 'test\tstatus\tduration_sec\n' > "$RESULTS_TSV"
: > "$FAIL_QUEUE"
rm -f "${RESULTS_TSV}.lock" "${FAIL_QUEUE}.lock"

TEST_LIST_FILE="$(mktemp /tmp/sway-suite-tests-XXXXXX)"
trap 'rm -f "$TEST_LIST_FILE"' EXIT

python3 - "$TESTS_DIR" "$SKIP_LIST" "$TEST_LIST_FILE" <<'PY'
from pathlib import Path
import sys

tests_dir = Path(sys.argv[1])
skip_file = Path(sys.argv[2])
out_file = Path(sys.argv[3])

skip = set()
if skip_file.is_file():
    skip = {line.strip() for line in skip_file.read_text(encoding="utf-8").splitlines() if line.strip()}

selected = [str(p) for p in sorted(tests_dir.glob("*.t")) if p.name not in skip]
out_file.write_text(("\n".join(selected) + "\n") if selected else "", encoding="utf-8")
print(f"Pass 1: running {len(selected)} tests (skipped {len(skip)} X11-only tests)")
PY

# Pass 1: run non-skipped tests; do not abort if individual tests fail.
if [ -s "$TEST_LIST_FILE" ]; then
    set +e
    tr '\n' '\0' < "$TEST_LIST_FILE" | xargs -0 -r -P "$JOBS" -n 1 "$RIG_DIR/bin/run-worker.sh"
    set -e
fi

# Pass 2: record failures with bounded concurrency (max 4).
if [ -s "$FAIL_QUEUE" ] && [ "${MAX_RECORD_FAILURES:-}" != "0" ]; then
    TOTAL_FAILS="$(wc -l < "$FAIL_QUEUE" | tr -d ' ')"
    if [ -n "${MAX_RECORD_FAILURES:-}" ] && [ "${MAX_RECORD_FAILURES}" -gt 0 ] 2>/dev/null; then
        echo "Pass 2: recording up to $MAX_RECORD_FAILURES of $TOTAL_FAILS failures (RECORD_JOBS=$RECORD_JOBS)"
        RECORD_INPUT="$(head -n "$MAX_RECORD_FAILURES" "$FAIL_QUEUE")"
    else
        echo "Pass 2: recording $TOTAL_FAILS failures (RECORD_JOBS=$RECORD_JOBS)"
        RECORD_INPUT="$(cat "$FAIL_QUEUE")"
    fi

    if [ -x "$RIG_DIR/bin/record-failure.sh" ]; then
        set +e
        printf '%s\n' "$RECORD_INPUT" | tr '\n' '\0' | xargs -0 -r -P "$RECORD_JOBS" -n 1 "$RIG_DIR/bin/record-failure.sh"
        set -e
    else
        echo "warning: $RIG_DIR/bin/record-failure.sh not found or not executable; skipping failure recording" >&2
    fi
else
    echo "Pass 2: no failures queued."
fi

REPORT_PATH="$ARTIFACTS_DIR/pr-report.md"
python3 "$RIG_DIR/tools/generate_report.py" \
    --triage "$TRIAGE_JSON" \
    --results "$RESULTS_TSV" \
    --artifacts-dir "$ARTIFACTS_DIR" \
    --out "$REPORT_PATH"

echo "Suite complete. Report written to $REPORT_PATH"
