#!/usr/bin/env bash
set -euo pipefail

# Isolate any preferences. Never use the runner's home or import a session.
export HOME
HOME=$(mktemp -d)
export LIBGL_ALWAYS_SOFTWARE=1
build/linux/x64/release/bundle/codex_shift --data-dir "$HOME/preview" &
app=$!
trap 'kill "$app" 2>/dev/null || true' EXIT
window=$(timeout 30 xdotool search --sync --onlyvisible --pid "$app" | head -n1)
sleep 2
kill -0 "$app"
import -window "$window" preview.png
test "$(identify -format '%k' preview.png)" -gt 32
