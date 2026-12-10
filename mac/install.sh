#!/bin/bash
# OwlBreak installer for macOS.
#   curl -fsSL https://raw.githubusercontent.com/divyanshurai27/OwlBreak/main/mac/install.sh | bash
#
# What it does, step by step:
#   1. downloads OwlBreak-mac.zip and its signature from the latest GitHub release
#   2. checks the signature against the developer's public key (below); stops if it doesn't match
#   3. puts OwlBreak.app in ~/Applications (no admin password needed) and opens it
# It sends nothing about you anywhere and needs no sudo.
set -euo pipefail

main() {
  local repo="divyanshurai27/OwlBreak"
  local base="https://github.com/$repo/releases/latest/download"
  local dest="$HOME/Applications"
  local tmp; tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT

  echo "🦉 Downloading OwlBreak..."
  curl -fsSL "$base/OwlBreak-mac.zip" -o "$tmp/OwlBreak-mac.zip"
  curl -fsSL "$base/OwlBreak-mac.zip.sig" -o "$tmp/sig.b64"

  # Public half of the release-signing key. The private half never leaves the developer's PC.
  cat > "$tmp/key.pem" <<'KEY'
-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAnQ9Ox+UD34podFqD65RL
st010F6d7OMcJYsKp0DmP1ihEWR9GfSl5ORRMGjI4tl9EP6EvAWencmUR+ADRqO2
ogeZZa+5klejJfn9b3TEjM8VMCLOpH0pzDUgfAsAt0RVKVgT5UrxY22Ouj83SPwy
USkcH3jGVlrXorGWsR0Jfl90TLN6MYWz3V0Wu3g8C/8Y3TdlnYMQN//ot/SvKVJO
Qbl2T8MiCy46vflVnjN1QXXywEfO4K96tCbWu5e/w1jSOktNToF5HuIx0q6TgmRY
wwEYi/LtFdUJGqizy80JwZsxADmETvBZMsJIoANK5wolUUlxi88rahDwAB9suFBd
MysBWNx3rQQKnwNOeR1iYLtpwwDorXAey54/kt62vfil3I5Tl6f/DvpcX/Gib4IT
2L44UCwdKdXEuiVHQqsD7lAq8AgSIIfqrctH5k04F6n74GJ4hgpvGLVdMDOyYU5I
/S5o2p051Df82DI5dcGqMWayD2vEfMhPPzl4hyEnTISZAgMBAAE=
-----END PUBLIC KEY-----
KEY

  echo "🔒 Checking the signature..."
  openssl base64 -d -A -in "$tmp/sig.b64" -out "$tmp/sig.bin"
  if ! openssl dgst -sha256 -verify "$tmp/key.pem" -signature "$tmp/sig.bin" "$tmp/OwlBreak-mac.zip" >/dev/null 2>&1; then
    echo "❌ Signature check failed. The download is not an official OwlBreak release, so nothing was installed."
    exit 1
  fi

  echo "📦 Installing to $dest/OwlBreak.app..."
  pkill -x OwlBreak 2>/dev/null || true
  mkdir -p "$dest"
  rm -rf "$dest/OwlBreak.app"
  ditto -x -k "$tmp/OwlBreak-mac.zip" "$dest"

  open "$dest/OwlBreak.app"
  echo "✅ Done! Look for the owl in the menu bar at the top of your screen."
}

main "$@"
