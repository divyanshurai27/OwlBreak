<div align="center">

<img src="docs/logo.png" width="120" alt="OwlBreak owl">

# OwlBreak

### A cute owl that looks after your eyes 👀

Every **20 minutes** of screen time, an owl flies in for **20 seconds** and reminds you to look away.<br>
It follows the **20-20-20 rule** eye doctors recommend against digital eye strain.

[![Latest release](https://img.shields.io/github/v/release/divyanshurai27/OwlBreak?label=version&color=7a5230)](https://github.com/divyanshurai27/OwlBreak/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/divyanshurai27/OwlBreak/total?color=f5a623)](https://github.com/divyanshurai27/OwlBreak/releases)
[![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows)](https://github.com/divyanshurai27/OwlBreak/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

### [⬇️ Download OwlBreak for Windows](https://github.com/divyanshurai27/OwlBreak/releases/latest)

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

1. Bump `AssemblyVersion` in `OwlBreak.cs`, then run `build.ps1`.
2. Run `sign.ps1`. It creates `OwlBreak.exe.sig` with the private key in `%USERPROFILE%\.owlbreak`.
3. Make a GitHub release tagged `v<version>` (for example `v1.2`) and upload **both** `OwlBreak.exe` and `OwlBreak.exe.sig`.
4. `downloads.ps1` shows download counts.

</details>

---

<div align="center">

**If OwlBreak helps your eyes, please give it a ⭐ and share it with a friend who stares at screens all day.**

MIT License · Made with 🦉 for tired eyes

</div>
