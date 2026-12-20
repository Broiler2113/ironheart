#!/usr/bin/env bash
# Headless validation: import, lint every script/resource, load the project,
# run unit tests and scenario scenes. Any engine error or warning in the output
# counts as a failure. Usage: tools/check.sh [--fast]   (--fast skips scenarios)
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
LOGDIR="${TMPDIR:-/tmp}/ironheart-check"
mkdir -p "$LOGDIR"
FAIL=0
# Engine output lines that indicate a problem. Godot 4.8 warns about the
# harmless GAMMA/PRIMARIES Radiance header tags in the CC0 Poly Haven HDRIs;
# those are vendor metadata, not a project warning.
BAD='SCRIPT ERROR|^ERROR|^WARNING|USER ERROR|USER WARNING|Parse Error|leaked at exit|still in use at exit'
IGNORE='Ignoring unsupported header information in HDR'

step() {
	local name="$1"; shift
	local log="$LOGDIR/$name.log"
	local start=$SECONDS
	"$@" >"$log" 2>&1
	local code=$?
	local bad
	bad=$(grep -E "$BAD" "$log" | grep -v -F "$IGNORE" | head -20)
	if [ $code -ne 0 ] || [ -n "$bad" ]; then
		echo "FAIL  $name (exit $code, $((SECONDS - start))s) - see $log"
		[ -n "$bad" ] && echo "$bad" | sed 's/^/      /'
		[ -z "$bad" ] && tail -15 "$log" | sed 's/^/      /'
		FAIL=1
	else
		echo "ok    $name ($((SECONDS - start))s)"
	fi
}

step import "$GODOT" --headless --path . --import
step lint "$GODOT" --headless --path . --script res://tools/lint.gd
step load "$GODOT" --headless --path . --quit
step assets env GODOT="$GODOT" bash tools/check_assets.sh
step unit "$GODOT" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json
TIMEOUT_CMD=()
if command -v timeout >/dev/null 2>&1; then
	TIMEOUT_CMD=(timeout 900)
elif command -v gtimeout >/dev/null 2>&1; then
	TIMEOUT_CMD=(gtimeout 900)
fi

if [ "${1:-}" != "--fast" ] && [ $FAIL -eq 0 ]; then  # a parse error would hang a scenario
	for scn in tests/scenarios/*.tscn tests/perf/*.tscn; do
		[ -e "$scn" ] || continue
		step "$(basename "$(dirname "$scn")")_$(basename "$scn" .tscn)" ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} "$GODOT" --headless --path . --fixed-fps 60 --quit-after 90000 "res://$scn"
	done
fi
exit $FAIL
