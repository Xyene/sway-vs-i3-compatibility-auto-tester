#!/bin/sh
set -eu
cd "$(dirname "$0")"
RIG_DIR="$(pwd)"
SWAY_PROJECT_DIR="$(cd .. && pwd)"
docker build --platform linux/amd64 -t sway-test-rig:trixie .
if docker container inspect sway-test-rig >/dev/null 2>&1; then
    docker rm -f sway-test-rig >/dev/null
fi
docker run -d --init --shm-size=512m --name sway-test-rig --platform linux/amd64 \
    --mount "type=bind,src=${SWAY_PROJECT_DIR},dst=/work,readonly" \
    --mount "type=bind,src=${RIG_DIR},dst=/rig" \
    --security-opt no-new-privileges --cap-drop ALL sway-test-rig:trixie
