#!/usr/bin/env bash
# Shared process-tree and runtime-environment cleanup helpers.

kill_descendants() {
    local pid="$1"
    local sig="$2"
    local child
    [ -n "$pid" ] || return 0
    for child in $(pgrep -P "$pid" 2>/dev/null || true); do
        kill_descendants "$child" "$sig"
        kill "-$sig" "$child" 2>/dev/null || true
    done
}

kill_env_procs() {
    local sig="$1"
    shift
    [ "$#" -gt 0 ] || return 0
    local grep_args=()
    local kv
    for kv in "$@"; do
        grep_args+=(-e "$kv")
    done
    local env_file pid
    for env_file in /proc/[0-9]*/environ; do
        [ -r "$env_file" ] || continue
        pid="${env_file#/proc/}"
        pid="${pid%/environ}"
        [ "$pid" = "$$" ] && continue
        if grep -qzFx "${grep_args[@]}" "$env_file" 2>/dev/null; then
            kill "-$sig" "$pid" 2>/dev/null || true
        fi
    done
}

terminate_worker_tree() {
    local child_pid="$1"
    shift

    if [ -n "$child_pid" ]; then
        kill_descendants "$child_pid" TERM
        kill -TERM "$child_pid" 2>/dev/null || true
    fi
    kill_descendants "$$" TERM
    if [ "$#" -gt 0 ]; then
        kill_env_procs TERM "$@"
    fi

    sleep 0.1 2>/dev/null || true

    if [ -n "$child_pid" ]; then
        kill_descendants "$child_pid" KILL
        kill -KILL "$child_pid" 2>/dev/null || true
        wait "$child_pid" 2>/dev/null || true
    fi
    kill_descendants "$$" KILL
    if [ "$#" -gt 0 ]; then
        kill_env_procs KILL "$@"
    fi
}
