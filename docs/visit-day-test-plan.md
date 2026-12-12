# Visit-Day Test Plan

Real hardware is only available during visits, so collect everything in one go. Bring a USB stick holding:

- the latest Heirloom `.dmg`;
- Chromium Legacy's last **stable** build as a baseline (https://github.com/blueboxd/chromium-legacy/releases/tag/stable);
- `scripts/collect-machine-info.sh`.

Record the results for each iMac in `docs/visits/YYYY-MM-DD-<machine>.md`.

## 1. Inventory (5 min per machine)

```sh
sw_vers
system_profiler SPHardwareDataType SPDisplaysDataType SPStorageDataType SPMemoryDataType
sysctl -n machdep.cpu.brand_string machdep.cpu.features
```

- [ ] Model identifier, CPU, RAM, GPU (with VRAM), and OS build
- [ ] Disk: HDD, Fusion drive or SSD, plus free space
- [ ] Which browsers are currently installed and in use, and any apps that depend on the old OS
- [ ] Can the machine be reached remotely between visits (Screen Sharing/SSH, and is the family OK with it)? This would change the whole testing loop.

## 2. Baseline: Chromium Legacy stable (first visit only)

This tells us what our target code base already does on this exact hardware, before we change anything.

- [ ] It launches. Note the `chrome://version` build number.
- [ ] `chrome://gpu`: save the page (it has a "Copy report to clipboard" button). Note whether GPU compositing, rasterization and video decode are "Hardware accelerated", and any listed problems.
- [ ] Gmail checks (below)
- [ ] YouTube checks (below)

## 3. Heirloom build

Already verified on the build host (Rosetta, forced 10.10 code paths): page loads, JS, workers, HTTPS, YouTube H.264 playback, Gmail sign-in page. So on the iMac, look specifically for **launch/dyld errors, sandbox errors, GPU rendering, and smoothness**.

- [ ] **Before installing over an existing Heirloom:** copy `~/Library/Application Support/Heirloom` to the USB stick (the profile backup is the rollback across Chromium milestones), and keep the previous `.dmg` on the stick
- [ ] Opens from the `.dmg` and gets past Gatekeeper (right-click → Open on 10.10/10.11)
- [ ] `chrome://version` shows the expected milestone
- [ ] `chrome://gpu` saved, and compared with the baseline
- [ ] Gmail and YouTube checks
- [ ] Memory: 10 tabs (Gmail, YouTube, 8 news sites). Note Activity Monitor's memory pressure and swap used.
- [ ] Leave it running during the visit and note any crashes (`~/Library/Logs/DiagnosticReports`)
- [ ] **Updater:** open `chrome://settings/help`. It must say "Heirloom is up to date" (or show an update downloading if one was published). An error there names the manifest URL problem; see `docs/updates.md`.
- [ ] **Keychain:** first launch must not show a Keychain dialog (the app creates `Heirloom Safe Storage` itself). If "Heirloom wants to use your confidential information stored in 'Heirloom Safe Storage'" appears at any point, click **Always Allow**, never Deny (Deny drops every cookie, including the Gmail login). Note when it appeared.
- [ ] After the update's relaunch: still signed in to Gmail, and no Keychain dialog. A dialog here means the code requirement changed between builds (signing identity problem) and the ACL did not carry over.
- [ ] If an update is offered: let it download, click Relaunch, confirm `chrome://version` shows the new version, and that `~/Library/Application Support/Heirloom Updater/Previous/` holds the old app (the rollback copy)

### Gmail

- [ ] The standard Gmail UI loads (not an "unsupported browser" page). Time from cold start to a usable inbox: ___ s
- [ ] Open a thread, reply, compose a new message, attach a photo, send
- [ ] Search, archive, delete
- [ ] Copy/paste: text from TextEdit into an email; a link from Safari; an image; a file dragged from Finder as an attachment (the clipboard code was ported without Chromium Legacy's rewrite)
- [ ] Sign in with 2FA works (this also tests the passkey-disabled fallback)
- [ ] Paste an image into a compose window, and drag a file from Finder onto it (exercises the backfilled `UTType` class)
- [ ] Download an attachment: the Dock icon shows progress, and the download finishes (backfilled `NSProgress`)
- [ ] Save a page with File ▸ Save As (the file-format popup in the save dialog uses backfilled layout anchors)
- [ ] Enter and leave fullscreen (classic fullscreen is used below macOS 11, not immersive); the toolbar appears on mouse-over at the top
- [ ] Quit and relaunch: windows reopen where they were (backfilled window-state archiving)

### YouTube

- [ ] Sign in, search, open a video
- [ ] "Stats for nerds": codec (**avc1** is expected, not vp09 or av01), resolution, dropped frames after 2 minutes at 720p: ___ / 1080p: ___
- [ ] Fullscreen playback is smooth, and audio stays in sync
- [ ] CPU load in Activity Monitor during playback: ___ %

### Updater (first time on hardware)
- [ ] `chrome://settings/help` shows "Chromium is up to date" (the published manifest is this build) and **no** "you'll need macOS 13" banner.
- [ ] If a newer build has been published since: it shows "Nearly up to date! Relaunch", Relaunch works, the About page then shows the new version, and `~/Library/Application Support/Heirloom Updater/Previous/` holds the old bundle plus README.txt. If not, note the About page text; it carries the updater's error message.

### What to expect in `chrome://gpu`
- "GL_RENDERER" should mention **ANGLE (… OpenGL …)**. Metal is disabled below 10.14 by driver bug list entry **9001** (check it's listed under "Driver Bug Workarounds" as `disable_metal`). If instead it says SwiftShader, note it: the OpenGL backend failed to initialise and the GPU log in `chrome://gpu` says why.
- Skia backend: **Ganesh**, not Graphite. WebGPU disabled.
- On Intel GPUs (Iris, Iris Pro, HD): GPU rasterisation and accelerated 2D canvas show as disabled (software-rendering entry 190). That's deliberate.
- On the NVIDIA iMacs (2012/2013 27-inch): GPU rasterisation shows as hardware accelerated. Scroll a text-heavy page and play a video: this is the one GPU path the build host could not exercise.

## If something goes wrong (capture the evidence, don't try to fix it on site)

Run from Terminal so errors are visible. Copy all output into the visit notes.

| Symptom | Command | What it tells us |
|---|---|---|
| App won't open or bounces once | `"/Applications/Heirloom.app/Contents/MacOS/Heirloom" 2>&1 \| tee ~/Desktop/ob-launch.txt` | A `dyld: Symbol not found: _xyz` line names the missing function. That goes into the compat shim or a weak import. |
| Opens, but every tab crashes ("Aw, Snap!") | same, plus `--enable-logging=stderr --v=1` | Look for "sandbox" or "Seatbelt" errors. They mean an SBPL rule 10.10 can't compile. |
| Tabs crash; check whether it's the sandbox | add `--no-sandbox` (**diagnosis only, never for daily use**) | If it works this way, it's a sandbox profile problem. |
| Black or garbled page rendering | first `--disable-gpu-rasterization`, then `--disable-gpu` | GPU raster into IOSurfaces on ANGLE OpenGL is the one GPU path the build host could not test. If the first flag fixes it, note the GPU model: it becomes a driver bug list entry. If only `--disable-gpu` helps, it's a GPU/ANGLE init problem; save `chrome://gpu`. |
| YouTube stutters | Stats for nerds codec; try `--disable-features=HeirloomPreferH264` | Shows whether H.264 forcing helps or hurts on that machine. |
| "unrecognized selector sent to instance" in the crash log | note the selector name | An AppKit method newer than 10.10 that isn't backfilled yet. It goes into `compat_objc.m`. |
| `dyld: Symbol not found: _xyz` | note the symbol | A strong import the SDK-stub audit missed (private library). It goes into `compat_mac.c` or `compat_frameworks.c`. |
| Hang or beachball | `sample Heirloom 10 -file ~/Desktop/ob-hang.txt` in another Terminal | A stack sample for event-loop/IPC hangs (kqueue port-set path). |

Crash reports: `~/Library/Logs/DiagnosticReports/Heirloom*`. Copy them all.

## 4. Bring home

- [ ] The saved `chrome://gpu` reports, the inventory output, crash reports, and notes
- [ ] Wipe any test Google account data the family didn't want kept
