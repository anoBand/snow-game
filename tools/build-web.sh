#!/usr/bin/env bash
# 웹 빌드: build/web/ 에 index.html, .wasm, .pck 등을 만든다.
# GODOT 환경 변수로 Godot 실행 파일 경로를 바꿀 수 있다.
set -euo pipefail
GODOT=${GODOT:-$HOME/tools/godot/4.7.2/Godot_v4.7.2-stable_linux.x86_64}
cd "$(dirname "$0")/.."
python3 tools/check_glyphs.py
rm -rf build/web && mkdir -p build/web
"$GODOT" --headless --import >/dev/null 2>&1 || true
"$GODOT" --headless --export-release "Web" build/web/index.html
ls -la build/web
