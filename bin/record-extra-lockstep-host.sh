#!/usr/bin/env bash
set -euo pipefail

RIG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${OUT_DIR:-$RIG_DIR/artifacts/extra-videos}"
NAME_SUFFIX="${NAME_SUFFIX:--vs-i3}"
EXPECT_SWAY_PASS="${EXPECT_SWAY_PASS:-0}"
SWAY_ROOT="${SWAY_ROOT:-/work/artifacts/opt/sway-dev}"
WORK_ROOT="$OUT_DIR/_work"
JOBS="${JOBS:-4}"

# Translate host OUT_DIR to container /rig/... path
case "$OUT_DIR" in
    "$RIG_DIR"/*) CONT_OUT_DIR="/rig/${OUT_DIR#$RIG_DIR/}" ;;
    /rig/*)       CONT_OUT_DIR="$OUT_DIR"; OUT_DIR="$RIG_DIR/${OUT_DIR#/rig/}" ;;
    *)            echo "error: OUT_DIR must be inside $RIG_DIR" >&2; exit 2 ;;
esac

mkdir -p "$OUT_DIR" "$WORK_ROOT"

TESTS=()
if [ "$#" -gt 0 ]; then
    for arg in "$@"; do
        TESTS+=("$(basename "$arg")")
    done
else
    while IFS= read -r f; do
        TESTS+=("$(basename "$f")")
    done < <(find "$RIG_DIR/extra-tests/t" -maxdepth 1 -name '*.t' | sort)
fi

if [ "${#TESTS[@]}" -eq 0 ]; then
    echo "error: no tests found" >&2
    exit 2
fi

record_one() {
    local base="$1"
    local stem="${base%.t}"
    local host_t="$RIG_DIR/extra-tests/t/$base"
    local cont_t="/rig/extra-tests/t/$base"
    local work_stem="$WORK_ROOT/$stem"
    local short="${stem%%-*}"
    local prefix="${stem}${NAME_SUFFIX}"

    rm -rf "$work_stem"
    mkdir -p "$work_stem/sway" "$work_stem/i3"

    local xvfb_size
    xvfb_size="$(python3 - "$host_t" <<'PY'
import re, sys, pathlib
txt = pathlib.Path(sys.argv[1]).read_text()
m = re.search(r"^\s*fake-outputs\s+(.+)$", txt, re.M)
if not m:
    print("1280x800")
    sys.exit(0)
mw = mh = 0
for part in m.group(1).strip().split(","):
    mm = re.match(r"(\d+)x(\d+)\+(\d+)\+(\d+)", part.strip())
    if mm:
        w, h, x, y = map(int, mm.groups())
        mw = max(mw, x + w)
        mh = max(mh, y + h)
print(f"{mw}x{mh}" if mw and mh else "1280x800")
PY
)"

    # 1. Capture Sway pass inside sway-test-rig
    docker exec -e STEM="$stem" -e SHORT="$short" -e CONT_T="$cont_t" \
        -e PREFIX="$prefix" -e CONT_OUT_DIR="$CONT_OUT_DIR" -e SWAY_ROOT="$SWAY_ROOT" \
        sway-test-rig bash -c '
        set -u
        workdir="$(mktemp -d /tmp/lsw-XXXXXX)"
        chmod 700 "$workdir"
        export XDG_RUNTIME_DIR="$workdir"
        export SWAY_RIG_WORKER_ID="$workdir"
        export SWAY_RIG_TMPDIR="$workdir"
        export OUTDIR="$workdir"
        export TESTNAME="$SHORT"
        export SWAY_XTEST_SHIM="${SWAY_XTEST_SHIM:-/rig/bin/sway-xtest-shim}"
        export I3_TEST_LIB="${I3_TEST_LIB:-/rig/build/i3-test-lib}"
        export PERL5LIB="/rig/lib:/rig/lib-common:$I3_TEST_LIB"
        export LOCKSTEP_DIR="${CONT_OUT_DIR}/_work/$STEM/sway"
        export LOCKSTEP_BACKEND="sway"
        unset WAYLAND_DISPLAY SWAYSOCK DISPLAY I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START
        timeout --kill-after=5s 120s perl "$CONT_T" > "${CONT_OUT_DIR}/${PREFIX}.sway.tap" 2>&1 || true
        if [ -r /rig/bin/lib/proc-cleanup.sh ]; then
            source /rig/bin/lib/proc-cleanup.sh
            kill_env_procs TERM "SWAY_RIG_WORKER_ID=$workdir"
            sleep 0.05
            kill_env_procs KILL "SWAY_RIG_WORKER_ID=$workdir"
        else
            for env_file in /proc/[0-9]*/environ; do
                [ -r "$env_file" ] || continue
                pid="${env_file#/proc/}"; pid="${pid%/environ}"
                [ "$pid" = "$$" ] && continue
                grep -qzFx "SWAY_RIG_WORKER_ID=$workdir" "$env_file" 2>/dev/null && kill -TERM "$pid" 2>/dev/null || true
            done
            sleep 0.05
            for env_file in /proc/[0-9]*/environ; do
                [ -r "$env_file" ] || continue
                pid="${env_file#/proc/}"; pid="${pid%/environ}"
                [ "$pid" = "$$" ] && continue
                grep -qzFx "SWAY_RIG_WORKER_ID=$workdir" "$env_file" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
            done
        fi
        rm -rf "$workdir"
    '

    # 2. Capture reference i3 pass inside i3-ref
    docker exec i3-ref rm -rf "/tmp/ls-i3-$stem" "/tmp/ls-i3-${stem}.tap"
    docker exec -e STEM="$stem" -e SHORT="$short" -e CONT_T="$cont_t" -e XVFB_SIZE="$xvfb_size" i3-ref bash -c '
        set -u
        workdir="$(mktemp -d /tmp/li3-XXXXXX)"
        chmod 700 "$workdir"
        mkdir -p "$workdir/inline" "/tmp/ls-i3-$STEM"
        disp="" lock=""
        for n in $(seq 50 249); do
            if [ ! -e "/tmp/.X${n}-lock" ] && [ ! -S "/tmp/.X11-unix/X${n}" ]; then
                if mkdir "/tmp/.ls-xvfb-${n}.lock" 2>/dev/null; then
                    disp="$n"; lock="/tmp/.ls-xvfb-${n}.lock"; break
                fi
            fi
        done
        [ -n "$disp" ] || { echo "no free X display" >&2; rm -rf "$workdir"; exit 2; }
        Xvfb ":${disp}" -screen 0 "${XVFB_SIZE}x24" -ac -nolisten tcp >"$workdir/xvfb.log" 2>&1 &
        xpid=$!
        for _ in $(seq 1 50); do [ -S "/tmp/.X11-unix/X${disp}" ] && break; sleep 0.05; done
        export DISPLAY=":${disp}"
        export XDG_RUNTIME_DIR="$workdir"
        export SWAY_RIG_WORKER_ID="$workdir"
        export SWAY_RIG_TMPDIR="$workdir"
        export PERL_INLINE_DIRECTORY="$workdir/inline"
        export OUTDIR="$workdir"
        export TESTNAME="$SHORT"
        export I3_TEST_LIB="${I3_TEST_LIB:-/rig/build/i3-test-lib}"
        export I3_REF_BIN="/usr/bin/i3"
        export PERL5LIB="/rig/lib-i3:/rig/lib-common:$I3_TEST_LIB"
        export LOCKSTEP_DIR="/tmp/ls-i3-$STEM"
        export LOCKSTEP_BACKEND="i3"
        export LOCKSTEP_XVFB_SIZE="$XVFB_SIZE"
        unset WAYLAND_DISPLAY SWAYSOCK I3SOCK SWAY_RECORD SWAY_EVENT_LOG SWAY_RECORD_START
        timeout --kill-after=5s 120s perl "$CONT_T" > "/tmp/ls-i3-${STEM}.tap" 2>&1 || true
        if [ -r /rig/bin/lib/proc-cleanup.sh ]; then
            source /rig/bin/lib/proc-cleanup.sh
            kill_env_procs TERM "SWAY_RIG_WORKER_ID=$workdir"
        else
            for env_file in /proc/[0-9]*/environ; do
                [ -r "$env_file" ] || continue
                pid="${env_file#/proc/}"; pid="${pid%/environ}"
                [ "$pid" = "$$" ] && continue
                grep -qzFx "SWAY_RIG_WORKER_ID=$workdir" "$env_file" 2>/dev/null && kill -TERM "$pid" 2>/dev/null || true
            done
        fi
        kill -TERM "$xpid" 2>/dev/null || true
        sleep 0.05
        kill -KILL "$xpid" 2>/dev/null || true
        wait "$xpid" 2>/dev/null || true
        rmdir "$lock" 2>/dev/null || true
        rm -rf "$workdir" "/tmp/nested-:${disp}" "/tmp/nested-:${disp}-activation" 2>/dev/null || true
    '

    docker cp "i3-ref:/tmp/ls-i3-$stem/." "$work_stem/i3/"
    docker cp "i3-ref:/tmp/ls-i3-${stem}.tap" "$OUT_DIR/${prefix}.i3.tap"
    docker exec i3-ref rm -rf "/tmp/ls-i3-$stem" "/tmp/ls-i3-${stem}.tap"

    # 3. Composite lockstep MP4 + GIF + meta.json inside sway-test-rig
    docker exec sway-test-rig python3 /rig/tools/render_lockstep.py \
        --sway-dir "${CONT_OUT_DIR}/_work/$stem/sway" \
        --i3-dir "${CONT_OUT_DIR}/_work/$stem/i3" \
        --test-name "$base" \
        --out-base "${CONT_OUT_DIR}/${prefix}" \
        --fail-frame-out "${CONT_OUT_DIR}/${prefix}.fail.png"

    rm -rf "$work_stem"
}

export RIG_DIR OUT_DIR CONT_OUT_DIR WORK_ROOT NAME_SUFFIX SWAY_ROOT
export -f record_one

printf '%s\n' "${TESTS[@]}" | xargs -P "$JOBS" -n 1 bash -c 'record_one "$1"' _
rmdir "$WORK_ROOT" 2>/dev/null || true

python3 - "$OUT_DIR" "$NAME_SUFFIX" "$EXPECT_SWAY_PASS" "${TESTS[@]}" <<'PY'
import json, pathlib, sys
out = pathlib.Path(sys.argv[1])
suffix = sys.argv[2]
expect_pass = (sys.argv[3] == "1")
tests = sys.argv[4:]
ok_cnt = 0
for t in tests:
    stem = t[:-2]
    meta_p = out / f"{stem}{suffix}.meta.json"
    mp4_p = out / f"{stem}{suffix}.mp4"
    gif_p = out / f"{stem}{suffix}.gif"
    if not (meta_p.is_file() and mp4_p.is_file() and gif_p.is_file()):
        print(f"MISSING {t}")
        continue
    m = json.loads(meta_p.read_text())
    if expect_pass:
        ok = (m["i3_fail"] == 0 and m["sway_fail"] == 0 and m["sway_pass"] >= 1 and m["total_steps"] > 0)
    else:
        ok = (m["i3_fail"] == 0 and m["sway_fail"] >= 1 and m["total_steps"] > 0)
    st = "OK" if ok else "BAD"
    if ok:
        ok_cnt += 1
    ts = [f["timestamp_mss"] for f in m["failures"]]
    print(f"{st} {t}: steps={m['total_steps']} dur={m['duration_sec']}s i3={m['i3_pass']}/{m['i3_pass']+m['i3_fail']} sway={m['sway_pass']}/{m['sway_pass']+m['sway_fail']} ts={ts}")
print(f"LOCKSTEP_SUMMARY {ok_cnt}/{len(tests)}")
sys.exit(0 if ok_cnt == len(tests) else 1)
PY
