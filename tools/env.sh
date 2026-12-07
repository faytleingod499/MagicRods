#!/bin/bash
# Paths used by the build and test scripts. Override by exporting before running.
export GODOT_HEADLESS="${GODOT_HEADLESS:-/home/claude/godot/Godot_v3.5.3-stable_linux_headless.64}"
export GODOT_WINDOWED="${GODOT_WINDOWED:-/home/claude/godot/Godot_v3.5.3-stable_x11.64}"
# the decompiled game: git clone --depth 1 https://github.com/Blizzardfur-Maxxx/Webfishing-Decompiled
export GAME="${GAME:-/home/claude/wf-game/decomp}"
TOOLS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export TOOLS
export REPO="$(dirname "$TOOLS")"
export WORK="$TOOLS/work"
mkdir -p "$WORK"
