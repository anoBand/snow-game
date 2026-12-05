#!/usr/bin/env bash
# 단위 테스트(headless): tests/run_tests.gd
set -euo pipefail
GODOT=${GODOT:-$HOME/tools/godot/4.7.2/Godot_v4.7.2-stable_linux.x86_64}
cd "$(dirname "$0")/.."
"$GODOT" --headless --import >/dev/null 2>&1 || true
"$GODOT" --headless --script res://tests/run_tests.gd
