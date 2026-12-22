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

# Only drive the known GTK layout on this isolated, fixed-size X display.
# Other desktop configurations still get the first-frame smoke check.
if [[ "$(identify -format '%wx%h' preview.png)" == 1280x720 ]]; then
  capture_page() {
    xdotool mousemove --window "$window" "$1" "$2" click 1
    xdotool mousemove 1400 900
    sleep 1
    import -window "$window" "$3.png"
  }
  capture_page 738 421 accounts
  xdotool key Escape
  sleep 1
  capture_page 77 170 usage
  capture_page 77 226 settings
fi
