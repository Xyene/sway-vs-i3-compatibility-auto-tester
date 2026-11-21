#!/usr/bin/env bash
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RIG_DIR="${RIG_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# shellcheck source=lib/proc-cleanup.sh
source "$SCRIPT_DIR/lib/proc-cleanup.sh"

OUT_DIR="${OUT_DIR:-$RIG_DIR/artifacts/extra-tests}"
MODE="${MODE:-both}"
mkdir -p "$OUT_DIR"

case "$MODE" in
    i3)   SUMMARY_TSV="$OUT_DIR/summary.i3.tsv";   printf "test\ti3_status\ti3_sec\n" > "$SUMMARY_TSV" ;;
    sway) SUMMARY_TSV="$OUT_DIR/summary.sway.tsv"; printf "test\tsway_status\tsway_sec\n" > "$SUMMARY_TSV" ;;
    both) SUMMARY_TSV="$OUT_DIR/summary.tsv";      printf "test\ti3_status\tsway_status\ti3_sec\tsway_sec\n" > "$SUMMARY_TSV" ;;
    *)    echo "error: invalid MODE=$MODE (expected i3|sway|both)" >&2; exit 2 ;;
esac

if [ "$#" -gt 0 ]; then
    TESTS=("$@")
else
    mapfile -t TESTS < <(find "$RIG_DIR/extra-tests/t" -maxdepth 1 -name '*.t' | sort)
fi

if [ "${#TESTS[@]}" -eq 0 ]; then
    echo "error: no tests found" >&2
    exit 2
fi

JOBS="${JOBS:-4}"
if [ -z "${I3_TEST_LIB:-}" ]; then
    if [ -d "$RIG_DIR/build/i3-test-lib" ]; then
        I3_TEST_LIB="$RIG_DIR/build/i3-test-lib"
    else
        I3_TEST_LIB="/rig/build/i3-test-lib"
    fi
fi
export I3_TEST_LIB
export SWAY_ROOT="${SWAY_ROOT:-/work/artifacts/opt/sway-dev}"
if [ -z "${SWAY_XTEST_SHIM:-}" ]; then
    if [ -x "$RIG_DIR/bin/sway-xtest-shim" ]; then
        SWAY_XTEST_SHIM="$RIG_DIR/bin/sway-xtest-shim"
    else
        SWAY_XTEST_SHIM="/rig/bin/sway-xtest-shim"
    fi
fi
export SWAY_XTEST_SHIM
export I3_REF_BIN="${I3_REF_BIN:-/usr/bin/i3}"
export TEST_TIMEOUT="${TEST_TIMEOUT:-60s}"

run_one_i3() {
    local test_file="$1" out_log="$2"
    local stem; stem="$(basename "$test_file" .t)"
    local short="${stem%%-*}"
    local workdir; workdir="$(mktemp -d /tmp/ei-XXXXXX)"
    chmod 700 "$workdir"
    mkdir -p "$workdir/inline" "$workdir/out"

    local disp_num="" lock_dir=""
    for n in $(seq 50 249); do
        if [ ! -e "/tmp/.X${n}-lock" ] && [ ! -S "/tmp/.X11-unix/X${n}" ]; then
            if mkdir "/tmp/.extra-xvfb-${n}.lock" 2>/dev/null; then
                disp_num="$n"
                lock_dir="/tmp/.extra-xvfb-${n}.lock"
                break
            fi
        fi
    done
    if [ -z "$disp_num" ]; then
        echo "BAIL OUT: no free X display" > "$out_log"
        rm -rf "$workdir"
        return 2
    fi

    local xvfb_pid="" rc=1
    cleanup_i3() {
        kill_env_procs TERM "SWAY_RIG_WORKER_ID=${workdir}"
        [ -n "$xvfb_pid" ] && kill -TERM "$xvfb_pid" 2>/dev/null || true
        sleep 0.05
        kill_env_procs KILL "SWAY_RIG_WORKER_ID=${workdir}"
        [ -n "$xvfb_pid" ] && kill -KILL "$xvfb_pid" 2>/dev/null || true
        [ -n "$xvfb_pid" ] && wait "$xvfb_pid" 2>/dev/null || true
        [ -n "$lock_dir" ] && rmdir "$lock_dir" 2>/dev/null || true
        rm -rf "$workdir" "/tmp/nested-:${disp_num}" "/tmp/nested-:${disp_num}-activation" 2>/dev/null || true
    }

    Xvfb ":${disp_num}" -screen 0 1280x800x24 -ac -nolisten tcp >"$workdir/xvfb.log" 2>&1 &
    xvfb_pid=$!
    for _ in $(seq 1 50); do
        [ -S "/tmp/.X11-unix/X${disp_num}" ] && break
        sleep 0.05
    done
    if [ ! -S "/tmp/.X11-unix/X${disp_num}" ]; then
        cat "$workdir/xvfb.log" > "$out_log"
        cleanup_i3
        return 1
    fi

    (
        export DISPLAY=":${disp_num}"
        export XDG_RUNTIME_DIR="$workdir"
        export SWAY_RIG_WORKER_ID="$workdir"
        export SWAY_RIG_TMPDIR="$workdir"
        export PERL_INLINE_DIRECTORY="$workdir/inline"
        export OUTDIR="$workdir/out"
        export TESTNAME="$short"
        export PERL5LIB="$RIG_DIR/lib-i3:$RIG_DIR/lib-common:$I3_TEST_LIB"
        unset WAYLAND_DISPLAY SWAYSOCK I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START
        timeout --kill-after=5s "$TEST_TIMEOUT" prove -v "$test_file" >"$out_log" 2>&1
    )
    rc=$?
    cleanup_i3
    return "$rc"
}

run_one_sway() {
    local test_file="$1" out_log="$2"
    local stem; stem="$(basename "$test_file" .t)"
    local short="${stem%%-*}"
    local workdir; workdir="$(mktemp -d /tmp/es-XXXXXX)"
    chmod 700 "$workdir"
    mkdir -p "$workdir/out"

    (
        export XDG_RUNTIME_DIR="$workdir"
        export SWAY_RIG_WORKER_ID="$workdir"
        export SWAY_RIG_TMPDIR="$workdir"
        export OUTDIR="$workdir/out"
        export TESTNAME="$short"
        export PERL5LIB="$RIG_DIR/lib:$RIG_DIR/lib-common:$I3_TEST_LIB"
        unset WAYLAND_DISPLAY SWAYSOCK DISPLAY I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START
        timeout --kill-after=5s "$TEST_TIMEOUT" prove -v "$test_file" >"$out_log" 2>&1
    )
    local rc=$?
    kill_env_procs TERM "SWAY_RIG_WORKER_ID=${workdir}"
    sleep 0.05
    kill_env_procs KILL "SWAY_RIG_WORKER_ID=${workdir}"
    rm -rf "$workdir"
    return "$rc"
}

run_pair() {
    local test_file="$1"
    local base; base="$(basename "$test_file")"
    local stem="${base%.t}"

    local t0 t1 i3_sec="" sway_sec="" i3_rc=0 sway_rc=0 i3_st="" sway_st=""
    if [ "$MODE" = "i3" ] || [ "$MODE" = "both" ]; then
        t0="$(date +%s%N)"
        run_one_i3 "$test_file" "$OUT_DIR/${stem}.i3.tap"
        i3_rc=$?
        t1="$(date +%s%N)"
        i3_sec="$(awk -v s="$t0" -v e="$t1" 'BEGIN { printf "%.2f", (e-s)/1e9 }')"
        i3_st=$([ "$i3_rc" -eq 0 ] && echo "PASS" || echo "FAIL")
    fi

    if [ "$MODE" = "sway" ] || [ "$MODE" = "both" ]; then
        t0="$(date +%s%N)"
        run_one_sway "$test_file" "$OUT_DIR/${stem}.sway.tap"
        sway_rc=$?
        t1="$(date +%s%N)"
        sway_sec="$(awk -v s="$t0" -v e="$t1" 'BEGIN { printf "%.2f", (e-s)/1e9 }')"
        sway_st=$([ "$sway_rc" -eq 0 ] && echo "PASS" || echo "FAIL")
    fi

    (
        flock -x 200
        if [ "$MODE" = "i3" ]; then
            printf "%s\t%s\t%s\n" "$base" "$i3_st" "$i3_sec" >> "$SUMMARY_TSV"
            printf "%-48s i3=%-4s (%ss)\n" "$base" "$i3_st" "$i3_sec"
        elif [ "$MODE" = "sway" ]; then
            printf "%s\t%s\t%s\n" "$base" "$sway_st" "$sway_sec" >> "$SUMMARY_TSV"
            printf "%-48s sway=%-4s (%ss)\n" "$base" "$sway_st" "$sway_sec"
        else
            printf "%s\t%s\t%s\t%s\t%s\n" "$base" "$i3_st" "$sway_st" "$i3_sec" "$sway_sec" >> "$SUMMARY_TSV"
            printf "%-48s i3=%-4s (%ss)  sway=%-4s (%ss)\n" "$base" "$i3_st" "$i3_sec" "$sway_st" "$sway_sec"
        fi
    ) 200>"${SUMMARY_TSV}.lock"
}

export -f run_pair run_one_i3 run_one_sway kill_env_procs kill_descendants
export RIG_DIR MODE OUT_DIR SUMMARY_TSV I3_TEST_LIB SWAY_ROOT SWAY_XTEST_SHIM I3_REF_BIN TEST_TIMEOUT

printf '%s\n' "${TESTS[@]}" | xargs -P "$JOBS" -n 1 bash -c 'run_pair "$1"' _

{
    head -n 1 "$SUMMARY_TSV"
    tail -n +2 "$SUMMARY_TSV" | sort
} > "${SUMMARY_TSV}.sorted"
mv "${SUMMARY_TSV}.sorted" "$SUMMARY_TSV"
rm -f "${SUMMARY_TSV}.lock"

TOTAL=$(tail -n +2 "$SUMMARY_TSV" | wc -l)
if [ "$MODE" = "i3" ]; then
    I3_PASS=$(awk -F'\t' 'NR>1 && $2=="PASS" {c++} END {print c+0}' "$SUMMARY_TSV")
    echo "=== I3 RUN SUMMARY: $I3_PASS/$TOTAL PASS ==="
    [ "$I3_PASS" -eq "$TOTAL" ] && exit 0 || exit 1
elif [ "$MODE" = "sway" ]; then
    SWAY_FAIL=$(awk -F'\t' 'NR>1 && $2=="FAIL" {c++} END {print c+0}' "$SUMMARY_TSV")
    echo "=== SWAY RUN SUMMARY: $SWAY_FAIL/$TOTAL FAIL (as expected) ==="
    [ "$SWAY_FAIL" -eq "$TOTAL" ] && exit 0 || exit 1
else
    CONFIRMED=$(awk -F'\t' 'NR>1 && $2=="PASS" && $3=="FAIL" {c++} END {print c+0}' "$SUMMARY_TSV")
    I3_FAIL=$(awk -F'\t' 'NR>1 && $2!="PASS" {c++} END {print c+0}' "$SUMMARY_TSV")
    SWAY_PASS=$(awk -F'\t' 'NR>1 && $3=="PASS" {c++} END {print c+0}' "$SUMMARY_TSV")
    echo "=== EXTRA TESTS SUMMARY ==="
    echo "Total: $TOTAL | Confirmed (i3=PASS, Sway=FAIL): $CONFIRMED | i3=FAIL: $I3_FAIL | Sway=PASS: $SWAY_PASS"
    [ "$CONFIRMED" -eq "$TOTAL" ] && [ "$I3_FAIL" -eq 0 ] && [ "$SWAY_PASS" -eq 0 ] && exit 0 || exit 1
fi
