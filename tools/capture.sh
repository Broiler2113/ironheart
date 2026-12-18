#!/usr/bin/env bash
# Renders a scene with the real renderer (software Vulkan under Xvfb if there
# is no display) and saves a screenshot.
# Usage: tools/capture.sh <scene res path> <out res path> [frames] [setup] [extra godot args...]
# QUALITY=low|medium|high|ultra pins the quality tier. It prints the frame's
# draw calls, objects and primitives when it saves.
set -u
cd "$(dirname "$0")/.."
SCENE="$1"; OUT="$2"; FRAMES="${3:-120}"; SETUP="${4:-}"; shift $(( $# < 4 ? $# : 4 ))
RUN=()
# Xvfb is a Linux-only helper; macOS captures use the real window server.
if [ -z "${DISPLAY:-}" ] && [ "$(uname -s)" = "Linux" ]; then
	RUN=(xvfb-run -a -s "-screen 0 1920x1080x24")
fi
${RUN[@]+"${RUN[@]}"} "${GODOT:-godot}" --path . --audio-driver Dummy --resolution 1600x900 "$@" "$SCENE" -- --capture="$OUT" --capture-frames="$FRAMES" ${SETUP:+--capture-setup="$SETUP"} ${QUALITY:+--quality="$QUALITY"}
