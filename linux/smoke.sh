#!/bin/bash
# On-screen check on a virtual display (CI): full-screen break, Esc, no-tray window, compact popup.
set -uo pipefail
out="$PWD/linux/build/smoke"
mkdir -p "$out"
export DISPLAY=:99
Xvfb :99 -screen 0 1280x800x24 >/dev/null 2>&1 &
sleep 2
openbox >/dev/null 2>&1 &
xcompmgr >/dev/null 2>&1 &   # compositor, so the break window is see-through like on a real desktop
sleep 2
# something behind the owl, like a real desktop
python3 - <<'PY' &
import gi; gi.require_version('Gtk', '3.0'); from gi.repository import Gtk
w = Gtk.Window(title='Desktop'); w.set_default_size(1280, 800); w.move(0, 0)
w.add(Gtk.Label(label='Some work window behind the owl')); w.show_all(); Gtk.main()
PY
sleep 2

export HOME="$(mktemp -d)"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME
export NO_AT_BRIDGE=1
mkdir -p "$HOME/.config/OwlBreak"
app="python3 linux/build/OwlBreak/owlbreak.py"
log="$out/app-log.txt"
shot() { import -window root "$out/$1.png"; echo "shot $1"; }

# 1. first run asks full screen or popup
$app --test >>"$log" 2>&1 &
pid=$!
sleep 5; shot 1-first-run-question
xdotool search --name '^OwlBreak$' windowactivate --sync key Return 2>/dev/null || xdotool key Return
sleep 6; shot 2-no-tray-window
kill $pid 2>/dev/null; sleep 1

# 2. full-screen break, then Esc closes it
echo '{"compact": false, "setupdone": true}' > "$HOME/.config/OwlBreak/settings.json"
$app --preview >>"$log" 2>&1 &
pid=$!
sleep 7; shot 3-full-break
xdotool key Escape
sleep 2; shot 4-after-esc
kill $pid 2>/dev/null; sleep 1

# 3. compact popup; with --test the next one comes back a minute after it ends
echo '{"compact": true, "setupdone": true}' > "$HOME/.config/OwlBreak/settings.json"
$app --preview --test >>"$log" 2>&1 &
pid=$!
sleep 5; shot 5-popup
sleep 20; shot 6-popup-gone
sleep 70; shot 7-popup-again
kill $pid 2>/dev/null; sleep 1

# 4. water break, full screen: tap "Drank it" and the glass is counted
echo '{"compact": false, "setupdone": true, "water": true}' > "$HOME/.config/OwlBreak/settings.json"
$app --preview --water >>"$log" 2>&1 &
pid=$!
sleep 4; shot 8-water-full
xdotool mousemove 600 737 click 1
sleep 0.8; shot 9-water-full-drank
sleep 3; shot 10-water-full-gone
kill $pid 2>/dev/null; sleep 1

# 5. water break, small popup
echo '{"compact": true, "setupdone": true, "water": true}' > "$HOME/.config/OwlBreak/settings.json"
$app --preview --water >>"$log" 2>&1 &
pid=$!
sleep 4; shot 11-water-popup
xdotool mousemove 1228 768 click 1
sleep 0.8; shot 12-water-popup-drank
sleep 3
kill $pid 2>/dev/null
echo "water: $(cat "$HOME/.config/OwlBreak/water.json" 2>/dev/null)" | tee "$out/water-count.txt"

cat "$HOME/.config/OwlBreak/stats.json" 2>/dev/null && echo
ls "$HOME/.config/autostart" "$HOME/.local/share/applications" 2>/dev/null
echo "--- app log ---"; cat "$log"
exit 0
