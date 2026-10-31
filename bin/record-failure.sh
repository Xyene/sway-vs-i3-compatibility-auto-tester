#!/usr/bin/env bash
set -u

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

OUT_DIR="${2:-${FAILURES_DIR:-$RIG_DIR/artifacts}}"
mkdir -p "$OUT_DIR"

TEST_BASENAME="$(basename "$TEST_FILE")"
NAME="${TEST_BASENAME%.*}"

WORKDIR="$(mktemp -d /tmp/sway-rec-XXXXXX)"
chmod 700 "$WORKDIR"
export XDG_RUNTIME_DIR="$WORKDIR"
export SWAY_RIG_WORKER_ID="$WORKDIR"
export SWAY_RIG_TMPDIR="$WORKDIR"
export OUTDIR="${OUTDIR:-$WORKDIR}"
export TESTNAME="${TESTNAME:-$TEST_BASENAME}"

unset WAYLAND_DISPLAY SWAYSOCK DISPLAY I3SOCK SWAY_RECORD_START

export SWAY_RECORD=1
export SWAY_EVENT_LOG="$WORKDIR/events.tsv"
export SWAY_RECORD_RAW="$WORKDIR/raw.mp4"
export SWAY_RECORD_START_FILE="$WORKDIR/record_start.txt"
export SWAY_RECORD_PID_FILE="$WORKDIR/wf_recorder.pid"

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

: > "$SWAY_EVENT_LOG"

WATCHER_PID=""
TEST_PID=""

stop_wf_recorder_pids() {
    local pids=()
    local p

    if [ -s "$SWAY_RECORD_PID_FILE" ]; then
        p="$(cat "$SWAY_RECORD_PID_FILE" 2>/dev/null || true)"
        if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then
            pids+=("$p")
        fi
    fi

    while IFS= read -r p; do
        [ -n "$p" ] || continue
        local seen=0 existing
        for existing in "${pids[@]:-}"; do
            if [ "$existing" = "$p" ]; then
                seen=1
                break
            fi
        done
        if [ "$seen" -eq 0 ]; then
            pids+=("$p")
        fi
    done < <(pgrep -f "wf-recorder.*${SWAY_RECORD_RAW}" 2>/dev/null || true)

    if [ "${#pids[@]}" -eq 0 ]; then
        return 0
    fi

    for p in "${pids[@]}"; do
        kill -INT "$p" 2>/dev/null || true
    done

    local i any_alive
    for i in $(seq 1 50); do
        any_alive=0
        for p in "${pids[@]}"; do
            if kill -0 "$p" 2>/dev/null; then
                any_alive=1
                break
            fi
        done
        [ "$any_alive" -eq 0 ] && return 0
        sleep 0.1
    done

    for p in "${pids[@]}"; do
        kill -TERM "$p" 2>/dev/null || true
    done
    sleep 0.5
    for p in "${pids[@]}"; do
        kill -KILL "$p" 2>/dev/null || true
    done
}

cleanup() {
    local saved_rc=$?
    trap - EXIT INT TERM

    if [ -n "$WATCHER_PID" ]; then
        kill -TERM "$WATCHER_PID" 2>/dev/null || true
        wait "$WATCHER_PID" 2>/dev/null || true
        WATCHER_PID=""
    fi

    stop_wf_recorder_pids

    terminate_worker_tree "$TEST_PID" \
        "XDG_RUNTIME_DIR=${WORKDIR}" \
        "SWAY_RIG_WORKER_ID=${SWAY_RIG_WORKER_ID}"

    rm -rf "$WORKDIR"
    return "$saved_rc"
}

trap cleanup EXIT INT TERM

watch_and_record() {
    local sock=""
    while true; do
        for candidate in "$WORKDIR"/wayland-* "$WORKDIR"/sway-rt-*/wayland-*; do
            [ -S "$candidate" ] || continue
            case "$candidate" in
                *.lock) continue ;;
            esac
            sock="$candidate"
            break
        done
        if [ -n "$sock" ]; then
            sleep 0.25
            if [ -s "$SWAY_RECORD_PID_FILE" ] || pgrep -f "wf-recorder.*${SWAY_RECORD_RAW}" >/dev/null 2>&1 || [ -s "$SWAY_RECORD_RAW" ]; then
                return 0
            fi
            export WAYLAND_DISPLAY="$(basename "$sock")"
            python3 -c 'import time; print(f"{time.clock_gettime(time.CLOCK_MONOTONIC):.6f}")' > "$SWAY_RECORD_START_FILE" 2>/dev/null || true
            wf-recorder -y -D --no-dmabuf -o HEADLESS-1 -c libx264 -p preset=ultrafast -p crf=23 -x yuv420p -r 30 -f "$SWAY_RECORD_RAW" >/dev/null 2>&1 &
            echo "$!" > "$SWAY_RECORD_PID_FILE"
            return 0
        fi
        sleep 0.1
    done
}

watch_and_record &
WATCHER_PID=$!

TAP_OUT="$OUT_DIR/${NAME}.tap"
timeout --kill-after=5s "${RECORD_TEST_TIMEOUT:-120s}" perl "$TEST_FILE" > "$TAP_OUT" 2>&1 &
TEST_PID=$!
wait "$TEST_PID" || true
TEST_PID=""

if [ -n "$WATCHER_PID" ]; then
    kill -TERM "$WATCHER_PID" 2>/dev/null || true
    wait "$WATCHER_PID" 2>/dev/null || true
    WATCHER_PID=""
fi

stop_wf_recorder_pids

EVENTS_OUT="$OUT_DIR/${NAME}.events.tsv"
cp -f "$SWAY_EVENT_LOG" "$EVENTS_OUT"

if [ ! -s "$SWAY_RECORD_RAW" ]; then
    echo "warning: no raw video recorded for $TEST_FILE; saved TAP and events only" >&2
    exit 0
fi

VID_STREAM="$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 "$SWAY_RECORD_RAW" 2>/dev/null || true)"
if [ -z "$VID_STREAM" ]; then
    echo "warning: raw video has no video stream for $TEST_FILE; saved TAP and events only" >&2
    exit 0
fi

VID_DIMS="$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=' ' "$SWAY_RECORD_RAW" 2>/dev/null || true)"
VID_W="${VID_DIMS%% *}"
VID_H="${VID_DIMS##* }"
if ! [[ "$VID_W" =~ ^[0-9]+$ ]] || ! [[ "$VID_H" =~ ^[0-9]+$ ]]; then
    VID_W=1280
    VID_H=720
fi

ASS_OUT="$OUT_DIR/${NAME}.ass"
python3 "$RIG_DIR/tools/events_to_ass.py" "$EVENTS_OUT" "$ASS_OUT" --width "$VID_W" --height "$VID_H"

ASS_FILTER_PATH="${ASS_OUT//\\/\\\\}"
ASS_FILTER_PATH="${ASS_FILTER_PATH//:/\\:}"
ASS_FILTER_PATH="${ASS_FILTER_PATH//\'/\\\'}"

MP4_OUT="$OUT_DIR/${NAME}.mp4"
GIF_OUT="$OUT_DIR/${NAME}.gif"

ffmpeg -y -v error -i "$SWAY_RECORD_RAW" \
    -vf "ass=${ASS_FILTER_PATH}" \
    -fps_mode cfr -r 30 \
    -c:v libx264 -preset fast -crf 23 -pix_fmt yuv420p \
    "$MP4_OUT"

ffmpeg -y -v error -i "$MP4_OUT" \
    -vf "fps=15,scale=960:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse" \
    "$GIF_OUT"
