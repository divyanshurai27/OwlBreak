<div align="center">

<img src="docs/logo.png" width="120" alt="OwlBreak owl">

# OwlBreak

### A cute owl that looks after your eyes 👀

Every **20 minutes** of screen time, an owl flies in for **20 seconds** and reminds you to look away.<br>
It follows the **20-20-20 rule** eye doctors recommend against digital eye strain.

[![Latest release](https://img.shields.io/github/v/release/divyanshurai27/OwlBreak?label=version&color=7a5230)](https://github.com/divyanshurai27/OwlBreak/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/divyanshurai27/OwlBreak/total?color=f5a623)](https://github.com/divyanshurai27/OwlBreak/releases)
[![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows)](https://github.com/divyanshurai27/OwlBreak/releases/latest)
[![macOS](https://img.shields.io/badge/macOS-11%2B-000000?logo=apple)](#-mac)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

### [⬇️ Download for Windows](https://github.com/divyanshurai27/OwlBreak/releases/latest) · [🍎 Install on Mac](#-mac)

*Free · ~100 KB · No account · No tracking*

<br>

<img src="docs/screenshot-full.png" width="760" alt="Full-screen break with the owl">

</div>

---

## ✨ Why OwlBreak?

Long hours at a screen cause dry, tired eyes and headaches. The fix is simple: **every 20 minutes, look at something 20 feet away for 20 seconds.** The hard part is remembering, so OwlBreak's owl remembers for you.

<table>
<tr>
<td width="50%" align="center"><img src="docs/screenshot-popup.png" alt="Small corner popup"><br><b>Small corner popup</b><br>Stays out of your way</td>
<td width="50%" align="center"><img src="docs/screenshot-hindi.png" alt="Popup in Hindi"><br><b>In your language</b><br>11 languages built in</td>
</tr>
</table>

## 🦉 Features

| | |
|---|---|
| 🖥️ **Screen-time aware** | Only counts time while the screen is on. Lock, sleep or screen off resets the timer. |
| 🎨 **Two styles** | A full-screen break or a small corner popup, both with a transparent background. |
| 🐣 **Animated owl** | The owl blinks, looks around and guides your eye exercises. You can also use your own GIF. |
| 📞 **Knows when you're busy** | Waits during video calls (camera or mic in use), games and presentations. |
| ⏰ **Your schedule** | Choose the interval (15/20/30/45 min), set work hours, or snooze for 5 min. |
| 🔥 **Streaks** | Tracks breaks today, your daily streak and your weekly total. |
| 🔋 **Battery friendly** | Sleeps on a single timer between breaks and uses almost no CPU. |
| 🔄 **Auto-updates** | Updates itself quietly, and only installs signed releases. |

## 🌏 Available in 11 languages

| Language | | The owl says... |
|---|---|---|
| English | English | Hoo hoo! Break time |
| Hinglish | Hinglish | Hoo hoo! Break time |
| Hindi | हिन्दी | हू हू! ब्रेक का समय |
| Bengali | বাংলা | হু হু! বিরতির সময় |
| Marathi | मराठी | हू हू! ब्रेकची वेळ |
| Telugu | తెలుగు | హూ హూ! విరామ సమయం |
| Tamil | தமிழ் | ஹூ ஹூ! ஓய்வு நேரம் |
| Gujarati | ગુજરાતી | હૂ હૂ! બ્રેકનો સમય |
| Kannada | ಕನ್ನಡ | ಹೂ ಹೂ! ವಿರಾಮದ ಸಮಯ |
| Malayalam | മലയാളം | ഹൂ ഹൂ! ഇടവേള സമയം |
| Punjabi | ਪੰਜਾਬੀ | ਹੂ ਹੂ! ਬ੍ਰੇਕ ਦਾ ਸਮਾਂ |

To switch, right-click the owl in the tray and choose **Language**. Want to add yours? Open an issue or a pull request.

## 🚀 Get started in 30 seconds

1. **[Download `OwlBreak.exe`](https://github.com/divyanshurai27/OwlBreak/releases/latest)**
2. **Double-click it** and choose full screen or small popup.
3. **That's it.** The owl lives in your tray next to the clock and starts with Windows.

> **"Windows protected your PC"?** The app isn't code-signed yet, so click **More info → Run anyway**. If your browser warns about the download, choose **Keep**. All the source code is right here for you to check.

Right-click the tray owl to take a break now, pause, change the style or language, or open **Settings**.

## 🍎 Mac

Open **Terminal** (press `Cmd + Space` and type *Terminal*), paste this line and press Enter:

```bash
curl -fsSL https://raw.githubusercontent.com/divyanshurai27/OwlBreak/main/mac/install.sh | bash
```

The owl appears in the menu bar at the top of your screen and starts at login. It needs no admin password, and it updates itself the same signed way as on Windows.

<details>
<summary><b>What does this command do?</b></summary>

It runs [`mac/install.sh`](mac/install.sh), a short script you can read first. The script:

1. downloads `OwlBreak-mac.zip` and its signature from the latest release,
2. **checks the signature** against the developer's public key and stops if it doesn't match,
3. puts `OwlBreak.app` in `~/Applications` and opens it.

</details>

<details>
<summary><b>Prefer not to use Terminal?</b></summary>

Download `OwlBreak-mac.zip` from the [latest release](https://github.com/divyanshurai27/OwlBreak/releases/latest), unzip it and open `OwlBreak.app`. macOS will say it can't verify the developer, because the app isn't notarized by Apple yet. Go to **System Settings → Privacy & Security** and click **Open Anyway**. You only need to do this once.

</details>

<details>
<summary><b>Uninstall</b></summary>

```bash
pkill -x OwlBreak; rm -rf ~/Applications/OwlBreak.app ~/Library/LaunchAgents/io.github.divyanshurai27.owlbreak.plist
```

</details>

The Mac version has everything except call detection, full-screen game detection and custom GIFs. Those are coming.

## 🔒 Privacy and security

- **Zero data collection.** Your stats and settings never leave your PC.
- **One network call a day**, only to check this repo for a new version.
- **Signed updates.** Every release is signed with a private key that never leaves the developer's PC. The app refuses any update that doesn't match, so even a hacked GitHub account couldn't push a fake one.
- **No admin rights**, ever. It runs from your user folder.

## 🛠️ Build it yourself

You don't need Visual Studio. It builds with the C# compiler that ships with Windows:

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

`OwlBreak.exe --test` uses a 1-minute interval, and `--preview` shows a break right away.

<details>
<summary><b>Releasing a new version (maintainer)</b></summary>

1. Bump the version in **both** `OwlBreak.cs` (`AssemblyVersion`) and `mac/Info.plist` (`CFBundleShortVersionString`), then run `build.ps1`.
2. Push, and download the `OwlBreak-mac` artifact from the **mac** GitHub Actions run (unzip it once to get `OwlBreak-mac.zip`).
3. Run `sign.ps1 OwlBreak.exe path\to\OwlBreak-mac.zip`. It creates a `.sig` next to each file, using the private key in `%USERPROFILE%\.owlbreak`.
4. Make a GitHub release tagged `v<version>` (for example `v1.2`) and upload all four files: `OwlBreak.exe`, `OwlBreak.exe.sig`, `OwlBreak-mac.zip` and `OwlBreak-mac.zip.sig`.
5. `downloads.ps1` shows download counts.

After changing `Strings.cs`, run `node mac/genstrings.js Strings.cs mac/Sources/Strings.swift` so the Mac app gets the same text.

</details>

---

<div align="center">

**If OwlBreak helps your eyes, please give it a ⭐ and share it with a friend who stares at screens all day.**

MIT License · Made with 🦉 for tired eyes

</div>
