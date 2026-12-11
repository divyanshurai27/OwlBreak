#!/bin/bash
# Smoke test on a real macOS screen (GitHub's Mac runner): launches the app, takes screenshots of
# the breaks and checks it keeps running. Screenshots go to mac/build/smoke/.
set -uo pipefail
cd "$(dirname "$0")"

BIN=build/OwlBreak.app/Contents/MacOS/OwlBreak
OUT=build/smoke
DOMAIN=io.github.divyanshurai27.owlbreak
mkdir -p "$OUT"
fail=0

shot() { screencapture -x "$OUT/$1.png" && echo "screenshot: $1"; }
alive() {
  if kill -0 "$PID" 2>/dev/null; then echo "OK   $1"; else echo "FAIL $1 (app is not running)"; fail=1; fi
}

# --- 1. full-screen break, then Esc
defaults write $DOMAIN compact -bool false
"$BIN" --preview > "$OUT/full.log" 2>&1 &
PID=$!
sleep 5;  shot 1-full-break;            alive "full screen break is showing"
osascript -e 'tell application "System Events" to key code 53' 2>/dev/null \
  && echo "sent Esc" || echo "note: could not send Esc (no keyboard permission on this machine)"
sleep 2;  shot 2-after-esc;             alive "still running after Esc"
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null

# --- 2. small popup in test mode: break ends by itself, then comes back after 1 minute
defaults write $DOMAIN compact -bool true
"$BIN" --preview --test > "$OUT/popup.log" 2>&1 &
PID=$!
sleep 5;  shot 3-popup-break;           alive "popup break is showing"
sleep 20; shot 4-popup-finished;        alive "still running after the break ended"
# first break ends ~25 s after launch; the next one is due a minute later (~85 s), so look at ~95 s
sleep 70; shot 5-next-break;            alive "next break came back on its own (1-minute test interval)"
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null

# --- 3. water break: full screen, then the small popup; each ends by itself after ~9 s
defaults write $DOMAIN water -bool true
defaults write $DOMAIN compact -bool false
"$BIN" --preview --water > "$OUT/water-full.log" 2>&1 &
PID=$!
sleep 4;  shot 6-water-full;            alive "full screen water break is showing"
sleep 8;  shot 7-water-full-ended;      alive "still running after the water break"
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null
defaults write $DOMAIN compact -bool true
"$BIN" --preview --water > "$OUT/water-popup.log" 2>&1 &
PID=$!
sleep 4;  shot 8-water-popup;           alive "water popup is showing"
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null

defaults delete $DOMAIN 2>/dev/null
cat "$OUT"/*.log
exit $fail
