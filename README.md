<div align="center">

# ruri wails releases

**The builds of ruri wails: the Mac app and the Windows build, with their checksums.**

</div>

---

Nothing but releases lives here. An installed ruri reads the [latest one](https://github.com/justin06lee/ruri-wails-releases/releases/latest) to update itself.

- **macOS (Apple silicon)**: `ruri-wails.zip` holds the app, signed with a Developer ID and notarized.
- **Windows (x64)**: `ruri-wails_windows_amd64.zip` holds a folder with `ruri.exe` and `ruri-agent.exe`. Unpack it anywhere you can write to and run `ruri.exe`. It is not signed, so SmartScreen asks before the first run. It needs WebView2, which Windows 11 has and Edge brings to Windows 10.
- `checksums.txt` has the SHA-256 of each.

`.github/workflows/windows.yml` runs a release's Windows build on a real Windows machine (`scripts/smoke.ps1`): the window opens, its agent starts, a phone's pairing works against it, and it updates itself.
