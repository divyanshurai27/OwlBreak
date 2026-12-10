#!/bin/bash
# OwlBreak installer for Linux.
#   curl -fsSL https://raw.githubusercontent.com/divyanshurai27/OwlBreak/main/linux/install.sh | bash
#
# What it does, step by step:
#   1. checks that Python 3 with GTK 3 is present (it is on Ubuntu, Fedora, Mint and most desktops)
#   2. downloads OwlBreak-linux.tar.gz and its signature from the latest GitHub release
#   3. checks the signature against the developer's public key (below); stops if it doesn't match
#   4. puts OwlBreak in ~/.local/share/OwlBreak (no sudo needed) and starts it
# It sends nothing about you anywhere.
set -euo pipefail

main() {
  local repo="divyanshurai27/OwlBreak"
  local base="${OWLBREAK_BASE:-https://github.com/$repo/releases/latest/download}"
  local dest="${XDG_DATA_HOME:-$HOME/.local/share}/OwlBreak"
  local tmp; tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT

  if ! python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' >/dev/null 2>&1; then
    echo "❌ OwlBreak needs Python 3 with GTK 3. Install it, then run this command again:"
    echo "   Ubuntu, Debian, Mint:  sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1"
    echo "   Fedora:                sudo dnf install python3-gobject gtk3 libayatana-appindicator-gtk3"
    echo "   Arch, Manjaro:         sudo pacman -S python-gobject gtk3 libayatana-appindicator"
    exit 1
  fi

  echo "🦉 Downloading OwlBreak..."
  curl -fsSL "$base/OwlBreak-linux.tar.gz" -o "$tmp/OwlBreak-linux.tar.gz"
  curl -fsSL "$base/OwlBreak-linux.tar.gz.sig" -o "$tmp/sig.b64"

  echo "🔒 Checking the signature..."
  # RSA-3072 PKCS#1 v1.5 + SHA-256 with the public half of the release-signing key.
  # The private half never leaves the developer's PC.
  if ! python3 - "$tmp/OwlBreak-linux.tar.gz" "$tmp/sig.b64" <<'PY'
import base64, hashlib, hmac, sys
MODULUS = ('nQ9Ox+UD34podFqD65RLst010F6d7OMcJYsKp0DmP1ihEWR9GfSl5ORRMGjI4tl9EP6EvAWencmUR+ADRqO2ogeZZa+5klejJfn9'
           'b3TEjM8VMCLOpH0pzDUgfAsAt0RVKVgT5UrxY22Ouj83SPwyUSkcH3jGVlrXorGWsR0Jfl90TLN6MYWz3V0Wu3g8C/8Y3TdlnYMQN//o'
           't/SvKVJOQbl2T8MiCy46vflVnjN1QXXywEfO4K96tCbWu5e/w1jSOktNToF5HuIx0q6TgmRYwwEYi/LtFdUJGqizy80JwZsxADmETvBZ'
           'MsJIoANK5wolUUlxi88rahDwAB9suFBdMysBWNx3rQQKnwNOeR1iYLtpwwDorXAey54/kt62vfil3I5Tl6f/DvpcX/Gib4IT2L44UCwd'
           'KdXEuiVHQqsD7lAq8AgSIIfqrctH5k04F6n74GJ4hgpvGLVdMDOyYU5I/S5o2p051Df82DI5dcGqMWayD2vEfMhPPzl4hyEnTISZ')
data = open(sys.argv[1], 'rb').read()
try:
    sig = base64.b64decode(''.join(open(sys.argv[2]).read().split()), validate=True)
except ValueError:
    sys.exit(1)
nb = base64.b64decode(MODULUS)
n, k = int.from_bytes(nb, 'big'), len(nb)
s = int.from_bytes(sig, 'big')
if len(sig) != k or s >= n:
    sys.exit(1)
t = bytes.fromhex('3031300d060960864801650304020105000420') + hashlib.sha256(data).digest()
expected = b'\x00\x01' + b'\xff' * (k - len(t) - 3) + b'\x00' + t
sys.exit(0 if hmac.compare_digest(pow(s, 65537, n).to_bytes(k, 'big'), expected) else 1)
PY
  then
    echo "❌ Signature check failed. The download is not an official OwlBreak release, so nothing was installed."
    exit 1
  fi

  echo "📦 Installing to $dest..."
  mkdir -p "$tmp/x"
  tar -xzf "$tmp/OwlBreak-linux.tar.gz" -C "$tmp/x" --no-same-owner
  [ -f "$tmp/x/OwlBreak/owlbreak.py" ] || { echo "❌ The download looks broken. Nothing was installed."; exit 1; }
  pkill -f "OwlBreak/owlbreak.py" 2>/dev/null || true
  mkdir -p "$(dirname "$dest")"
  rm -rf "$dest"
  mv "$tmp/x/OwlBreak" "$dest"

  if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    setsid python3 "$dest/owlbreak.py" >/dev/null 2>&1 < /dev/null &
  fi

  echo "✅ Done! Look for the owl in the top bar or system tray."
  if ! python3 -c 'import gi; gi.require_version("AyatanaAppIndicator3", "0.1")' >/dev/null 2>&1 &&
     ! python3 -c 'import gi; gi.require_version("AppIndicator3", "0.1")' >/dev/null 2>&1; then
    echo "   No tray support found, so OwlBreak will show a small window instead. For a tray icon, install"
    echo "   gir1.2-ayatanaappindicator3-0.1 (Ubuntu) or libayatana-appindicator-gtk3 (Fedora)."
  fi
  echo "   On GNOME without a tray (e.g. Fedora), open OwlBreak from the app menu to see its window."
}

main "$@"
