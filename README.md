# 🧹 WinSweep

A simple Windows cleanup tool in a single script. If your C: drive keeps filling up with files you don't need, WinSweep cleans them up — and asks before it touches anything risky.

Built with Batch and PowerShell. Works on Windows 10 and 11. No installation: download `WinSweep.bat`, put it on your Desktop, and run it.

## ⬇️ Download (one click, no setup)

**[Download WinSweep.bat](https://raw.githubusercontent.com/MohamedAshraf366/WinSweep/main/WinSweep.bat)** — right-click the link and choose **Save link as...**, save it to your Desktop, then double-click it. That's it: no installer, no extraction, no other files needed.

Prefer a ZIP? Get the ready-made package from the **[latest release](https://github.com/MohamedAshraf366/WinSweep/releases/latest)** (`WinSweep-v1.5.zip`), extract it anywhere except a Temp folder, and run `WinSweep.bat`.

> Windows SmartScreen may warn about an unrecognized app because the script isn't code-signed. If you downloaded it from this repository, choose **More info → Run anyway**. You can also open the file in Notepad first and read every line — it's plain Batch + PowerShell.

## ✨ Features

- ✅ Cleans user and Windows temporary files
- ✅ Clears Chrome, Edge, Brave and Firefox cache — without touching passwords or history
- ✅ Removes old Windows Update downloads, error reports and crash dumps
- ✅ Empties the Recycle Bin, only after asking you
- ✅ Optional deep cleanup of old update components (DISM component cleanup)
- ✅ Lists startup programs that aren't running and lets you choose which to disable
- ✅ Shows how much disk space you gained
- ✅ Preview scan: see the size of every category before anything is deleted
- ✅ Optional restore point before cleaning, and a log file of what was done
- ✅ Clears thumbnail, icon and DirectX shader cache
- ✅ Deep scan (v1.5): finds unused files eating your C: drive — app/developer caches, Windows logs, large old user files, old installers/archives, and duplicate files by SHA-256 hash — writes an HTML report, then asks in the same run: clean GREEN (safe cache/logs) yes/no, pick YELLOW files by number, delete duplicate copies keeping the newest yes/no. RED system items are shown but never deleted. Excludes your Desktop and installed programs

## 🛡️ Built with safety in mind

- Asks before it starts cleaning
- Keeps your documents and downloads untouched
- Skips Windows Update cleanup when a restart is pending
- Recycle Bin and deep cleanup are separate yes/no choices
- Startup changes can be undone any time from Task Manager → Startup
- Refuses to run from inside the Temp folder, so it can't delete itself

## ⚙️ How to use

1. Download `WinSweep.bat` using the one-click link above and save it somewhere safe, like your Desktop (not in a Temp folder).
2. Double-click it. It will ask for administrator rights — Windows temp files, update downloads and crash dumps need them.
3. Review the preview scan. You can first run the optional deep scan: it writes a report (`%USERPROFILE%\WinSweep-report.html`), then asks whether to clean the GREEN safe cache/logs, which YELLOW files to delete (by number), and whether to delete duplicate copies keeping the newest. Then answer the prompts: start cleaning, create a restore point, empty the Recycle Bin, run deep cleanup, and pick any startup programs to disable.
4. At the end it reports how much free space you gained and saves a log to `%USERPROFILE%\WinSweep.log`.

> **Tip:** close your browsers before running, so their cache files aren't locked. Anything still in use is simply skipped.

## What exactly does it delete?

| Step | Location |
| --- | --- |
| User temp | `%LOCALAPPDATA%\Temp` |
| Windows temp | `%SystemRoot%\Temp` |
| Browser cache | `Cache`, `Code Cache` and `GPUCache` in every Chrome / Edge / Brave profile; `cache2` in every Firefox profile; Windows `INetCache` |
| Windows Update | `%SystemRoot%\SoftwareDistribution\Download` plus the Delivery Optimization cache (skipped if a restart is pending) |
| Error reports & dumps | Windows Error Reporting archive/queue, `%LOCALAPPDATA%\CrashDumps`, `%SystemRoot%\Minidump` |
| Thumbnail & shader cache | `thumbcache_*.db` / `iconcache_*.db` in Windows Explorer cache, `%LOCALAPPDATA%\D3DSCache` |
| Recycle Bin | Only if you answer yes |
| Deep cleanup | `DISM /Online /Cleanup-Image /StartComponentCleanup`, only if you answer yes |
| Deep scan | GREEN cache/logs only if you answer yes; YELLOW files only the numbers you pick; duplicate copies only if you answer yes (newest kept); RED never |
| Startup programs | Nothing is deleted — selected programs are marked disabled in `StartupApproved`, exactly like Task Manager does |

Folders themselves are kept; only their contents are removed. Locked or in-use files are skipped silently.

## Requirements

- Windows 10 or 11
- Administrator rights (the script requests them itself)
- PowerShell (included with Windows)

## License

[MIT](LICENSE) — free to use, modify and share.

Built by [Mohamed Ashraf](https://github.com/MohamedAshraf366). Feedback and improvements welcome — open an issue or a pull request.
