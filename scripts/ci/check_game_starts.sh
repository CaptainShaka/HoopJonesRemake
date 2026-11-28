#!/usr/bin/env bash
# A quick check before building, with none of the original's files (a fresh checkout has none):
# every script compiles, and the game starts and shows its "where to put the original" screen
# without logging an error. The build workflow runs it; it works on any machine with Godot.
#
# Usage: scripts/ci/check_game_starts.sh [project dir]      (default: HoopJones)
#   The project's assets must be imported first (godot --headless --import in the project dir).
# Needs: godot (or $GODOT).
set -euo pipefail

PROJECT=$(realpath "${1:-HoopJones}")
GODOT=${GODOT:-godot}
HERE=$(dirname "$(realpath "$0")")
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT

cd "$PROJECT"
"$GODOT" --headless --script "$HERE/check_scripts.gd"
"$GODOT" --headless --quit-after 300 2>&1 | tee "$LOG"
if grep -E "SCRIPT ERROR|Parse Error|Failed to load|Failed loading|Cannot open file" "$LOG"; then
	echo "::error::The game logged errors on start (above)."
	exit 1
fi
if ! grep -q "Hoop Jones remake" "$LOG"; then
	echo "::error::The game didn't write its start line to the log."
	exit 1
fi
echo "The game starts."
