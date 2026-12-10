# 🦉 OwlBreak

A tiny Windows app that looks after your eyes with the **20-20-20 rule**. After every 20 minutes of screen time, a cute owl flies in for 20 seconds and asks you to look far away and blink. Then it leaves until next time.

You install it once and it takes care of itself after that. There's no account, no server and nothing to click.

![Full-screen break with the owl](docs/screenshot-full.png)

| Small corner popup | In your language |
|---|---|
| ![Small popup](docs/screenshot-popup.png) | ![Popup in Hindi](docs/screenshot-hindi.png) |

## Download

1. Download **`OwlBreak.exe`** from the [latest release](https://github.com/divyanshurai27/OwlBreak/releases/latest).
2. Double-click it and choose whether breaks show full screen or as a small corner popup.
3. The owl moves into the tray next to the clock and starts with Windows from then on.

> Windows may show "Windows protected your PC" because the app isn't code-signed. Click **More info → Run anyway**. The full source is in this repo if you want to check what it does.

## Features

- Only counts **screen-on time**. Timing resets when the screen turns off, locks or sleeps.
- **Full screen or small popup** break, with a transparent background.
- A built-in animated owl, or your own **transparent GIF**.
- Breaks hold off during **video calls** (camera or mic in use) and full-screen games or presentations.
- **Snooze +5 min**, a choice of interval (15/20/30/45 min) and an optional owl sound.
- **Work hours only** mode with your own start and end times.
- Daily count, **streak** and weekly total.
- **11 languages**: English, Hinglish, हिन्दी, বাংলা, मराठी, తెలుగు, தமிழ், ગુજરાતી, ಕನ್ನಡ, മലയാളം, ਪੰਜਾਬੀ.
- Light on battery. It sleeps on a single timer between breaks.

## Privacy and security

- **No data collection.** Your stats and settings stay on your PC (`%APPDATA%\OwlBreak`).
- The only network call is a once-a-day check of this repo's latest release.
- **Signed updates.** Every release is signed with a private key that never leaves the developer's PC. The app installs an update only when the signature matches the public key built into it. Even if this GitHub account were taken over, nobody could push a fake update.
- Never asks for admin rights. It runs from `%LOCALAPPDATA%\OwlBreak`.
- Auto-update can be turned off in **Settings**.

## Build it yourself

You don't need Visual Studio. It builds with the C# compiler that ships with Windows:

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

`OwlBreak.exe --test` runs with a 1-minute interval, and `--preview` shows a break right away.

## Releasing (maintainer)

1. Bump `AssemblyVersion` in `OwlBreak.cs`, then run `build.ps1`.
2. Run `sign.ps1`. It creates `OwlBreak.exe.sig` using the private key in `%USERPROFILE%\.owlbreak`.
3. Make a GitHub release tagged `v<version>` (for example `v1.1`) and upload **both** `OwlBreak.exe` and `OwlBreak.exe.sig`.
4. `downloads.ps1` shows download counts.

## License

[MIT](LICENSE)
