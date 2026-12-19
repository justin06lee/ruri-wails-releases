<div align="center">

# ruri wails releases

**The builds of ruri wails: the Mac app, the Windows build and the Linux builds, with their checksums.**

</div>

---

Nothing but releases lives here. An installed ruri reads the [latest one](https://github.com/justin06lee/ruri-wails-releases/releases/latest) to update itself.

- **macOS (Apple silicon)**: `ruri-wails.zip` holds the app, signed with a Developer ID and notarized.
- **Windows (x64)**: `ruri-wails_windows_amd64.zip` holds a folder with `ruri.exe` and `ruri-agent.exe`. Unpack it anywhere you can write to and run `ruri.exe`. It is not signed, so SmartScreen asks before the first run. It needs WebView2, which Windows 11 has and Edge brings to Windows 10.
- **Linux (x64 and arm64)**: `ruri-wails_linux_amd64.tar.gz` and `ruri-wails_linux_arm64.tar.gz` hold a folder `ruri-wails` with `ruri` and `ruri-agent`. Unpack it anywhere you can write to and run `ruri`; it puts itself in your launcher. It needs GTK 3 and WebKitGTK 4.1 (`libgtk-3-0` and `libwebkit2gtk-4.1-0` on Debian and Ubuntu) and glibc 2.35 or newer, so Ubuntu 22.04, Debian 12, Fedora 36 and later.

  ```sh
  mkdir -p ~/.local/opt && curl -fsSL https://github.com/justin06lee/ruri-wails-releases/releases/latest/download/ruri-wails_linux_$(uname -m | sed 's/x86_64/amd64/;s/aarch64/arm64/').tar.gz | tar -xz -C ~/.local/opt && ~/.local/opt/ruri-wails/ruri
  ```
- `checksums.txt` has the SHA-256 of each.

`.github/workflows/windows.yml` runs a release's Windows build on a real Windows machine (`scripts/smoke.ps1`): the window opens, its agent starts, a phone's pairing works against it, and it updates itself. `.github/workflows/linux.yml` does the same for the Linux builds (`scripts/smoke.sh`), on Ubuntu 22.04 and 24.04 and on arm64.
