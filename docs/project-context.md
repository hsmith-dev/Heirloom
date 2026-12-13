# Heirloom: Project Context

> BMAD reads this folder (`project_knowledge` = `docs/`), so this file is the starting input for the Analyst, PM and Architect.
> Researched 2026-09-30. Anything marked **(verify)** is an assumption that needs checking before it drives a decision.

## Goal

A current Chromium-based browser that runs well on an Intel Mac with **OS X 10.10 Yosemite** or **OS X 10.11 El Capitan**, and renders modern websites correctly. That means current JS/CSS/Web APIs, TLS 1.3, and today's root certificates. It has to stay usable on that hardware, and it has to keep getting security updates.

## Name

The project was called OldBrowser until 2026-12-11, when it was renamed **Heirloom** ("modern Chromium for vintage Macs"). The name is what the family sees in the Dock and menu bar, and nothing had been installed yet, so the rename covered everything: the GitHub repo (`hsmith-dev/Heirloom`; the old name redirects), the bundle (`Heirloom.app`, `io.github.hsmith-dev.Heirloom`), the in-app product name, the profile directory (`~/Library/Application Support/Heirloom`, separate from any Chromium install), the updater's data directory (`~/Library/Application Support/Heirloom Updater`), and every identifier (`heirloom_*` GN args, `--heirloom-*` switches, `HEIRLOOM_*` environment variables, `overlay/heirloom/`). The local clone folder may still be called OldBrowser. The icon (2026-12-12) is a brass pocket-watch medallion with a globe face: an old keepsake that opens onto the web (`branding/`, `scripts/gen-icons.sh`).

## Users and target hardware

- **Who uses it:** the user's great aunt. These are family machines, not a public product (for now).
- **Machines:** several Intel iMacs from 2012, late 2013 and 2015, with i5/i7 CPUs and 8–16 GB RAM, running 10.10 or 10.11. The exact model and OS of each machine get recorded on the next visit.
- **Must-work sites (the acceptance tests):** **Gmail** (inbox, compose, attachments, search) and **YouTube** (browse, smooth 720p playback, sign-in).
- **Testing constraint:** the real machines are only reachable during in-person visits, weeks apart. Everything that can be verified on the build host must be verified there. Real-hardware checks get batched into a visit-day test plan.
- **OS is fixed:** the user decided to keep the current OS versions rather than upgrading via OpenCore Legacy Patcher. There may be old apps or familiarity reasons behind that.

### GPU notes by model (verify each machine on the visit)
| Model | Likely GPU | Metal on 10.11? |
|---|---|---|
| iMac 2012 (13,x) | NVIDIA GT 640M/650M/660M/675MX/680MX (Kepler) | Yes |
| iMac late 2013 (14,x) | NVIDIA GT 750M/755M/775M/780M, or Intel Iris Pro 5200 | Yes |
| iMac 2015 (16,x / 17,1) | Intel Iris 6100/Iris Pro 6200, or AMD R9 M380/M390/M395 (5K) | Yes |

Every target GPU supports Metal on **10.11**. On **10.10** there's no Metal at all, so those machines need the OpenGL/software path. **If the 10.10 machines could be moved up to 10.11** (a smaller, more familiar step than a modern macOS), all targets could share one Metal-capable rendering path. That would remove most of the graphics risk. It's worth raising with the family, but it's not required.

YouTube: Kepler, Haswell and Broadwell GPUs have hardware H.264 decode through VideoToolbox. None of them can hardware-decode VP9 or AV1. The browser should therefore steer YouTube to H.264 (avc1), for example by limiting VP9/AV1 in MSE `isTypeSupported` (h264ify-style), with a switch to turn it back on.

## Where things stand

| Fact | Detail |
|---|---|
| Last official Chrome on 10.10 | Chrome 87 (support ended with M88) |
| Last official Chrome on 10.11 / 10.12 | Chrome 103 (support ended with M104) |
| Existing fork | [blueboxd/chromium-legacy](https://github.com/blueboxd/chromium-legacy) targets 10.7+. The default branch is `master.lion`. The last binary release was 2024-05-29 (tag `1303823`, roughly M127). There was one attempted upstream merge on 2025-04-19, and nothing since. **The project has effectively stalled.** |
| Why sites break on old Chrome | Missing JS/CSS features, sites that block old user agents, and expired roots (e.g. Let's Encrypt chain changes). A modern Chromium fixes all of these. Chromium ships BoringSSL and the Chrome Root Store, so TLS and roots don't depend on the OS. |

## Strategic decision (recommended)

**Don't start from upstream Chromium.** Take Chromium Legacy's compatibility work as a starting point and carry it forward:

1. Pull Chromium Legacy's diff against its upstream merge base and split it into topic patches (`patches/`), grouped by subsystem.
2. Keep the project as a **patch series applied onto a pinned upstream tag**, as ungoogled-chromium does. Don't maintain a long-lived fork of the whole 100 GB tree. Rebasing a few hundred small patches onto each new release is manageable. Merging upstream into a giant fork is what stalled Chromium Legacy.
3. Track **Chrome Extended Stable** (a new milestone every 8 weeks) rather than Canary or Stable, to halve the rebase load. Ship security point releases between milestones.
4. Rebase forward from M127 **directly to the current Extended Stable (152.0.7977.149)** using `git apply --3way`. The 127 objects stay in the same shallow checkout, so 3-way merges work. Upstream 127 is **not** built: it wants the macOS 14 SDK, and the host only has SDK 27, where for example `CGDisplayCreateImage` is obsoleted. Building at 152 with `mac_deployment_target="10.10"` makes clang's `-Wunguarded-availability` errors list every API call that needs a guard. Those errors become the porting backlog.

## Build environment

- **Build host:** this Mac. It's Apple Silicon (arm64) with 18 cores, 48 GB RAM and about 1.6 TB free, and runs macOS 27. It cross-compiles with `target_cpu = "x64"`. The first full build should take several hours **(verify)**. The checkout needs about 100–150 GB.
- **Not yet installed:** full Xcode (`xcodebuild` is missing) and depot_tools.
- Chromium uses its own clang, lld and bundled libc++. That means the deployment target isn't limited by Apple's toolchain minimums, which is what makes a 10.10 target possible at all. It still needs `mac_deployment_target` overrides and a guard for every API newer than 10.10.
- **Test target:** the real old Mac, reached over SSH or Screen Sharing. An Intel 10.10 guest can't practically be virtualised on Apple Silicon, so a real device is required. It would help to have a second test machine, or an older Intel Mac that can run VMs.
- **CI:** hosted GitHub macOS runners can't finish a Chromium build inside the job limits. Builds will run locally, or on a self-hosted runner on this Mac.

## Known compatibility work areas

1. **Missing libc/system symbols on 10.10/10.11.** Examples: `clock_gettime`, `getentropy`, `os_unfair_lock`, `os_log` and `aligned_alloc` all arrived in 10.12+. These need shims or weak linking with fallbacks. Chromium Legacy already solved most of them.
2. **AppKit/Foundation APIs newer than 10.10.** Examples: `NSAppearance` dark mode (10.14), `UNUserNotificationCenter` (10.14; fall back to `NSUserNotification`), ScreenCaptureKit (fall back to `CGDisplayStream`), and Touch ID / LocalAuthentication (10.12.2). Every call site needs `@available` checks and a fallback or feature-off path.
3. **GPU and compositing.** 10.10 has no Metal, and Metal on 10.11 is limited. We need ANGLE's OpenGL backend or a software fallback (SwiftShader). This is the **highest-risk area**, because upstream keeps removing GL paths on macOS. It needs a spike early.
4. **Media.** VideoToolbox gives H.264 hardware decode. VP9/AV1 run in software, which is heavy on old CPUs. We'll need a policy that makes sites like YouTube prefer H.264 at modest resolutions.
5. **Memory.** Old Macs often have 4–8 GB. Options include tuning site isolation (a security trade-off to decide on explicitly), limiting renderer processes, tab discarding, and a lite mode.
6. **Code signing / Gatekeeper.** Ad-hoc signing or a Developer ID. Notarization stapling behaves differently on 10.10.

## Candidate features to remove or stub

Google sign-in/sync (we can't use Google API keys anyway), Widevine DRM (not licensable for a fork, so Netflix and similar won't work), passkeys / platform authenticator, Touch ID, Chrome-branded updater (swap in our own or Sparkle 1.x), ScreenCaptureKit capture, and possibly WebGPU (no Metal on 10.10).

## Non-negotiables

- Security: keep up with upstream security fixes. An unpatched modern browser is worse than no browser.
- No Google Chrome trademarks. We need our own name and icons.
- Keep the patch set small and topic-organised so each rebase stays manageable.

## Open questions

- Exact model identifier, GPU and OS of each iMac. Collect on the next visit with `system_profiler SPHardwareDataType SPDisplaysDataType; sw_vers`.
- Is each iMac on an HDD, Fusion drive or SSD? This decides whether disk I/O is the real bottleneck.
- Could the 10.10 machines move to 10.11? See the GPU notes.
- How updates reach the machines between visits: a self-hosted Sparkle 1.x feed, or manual installs during visits. Security fixes make an automatic path highly desirable.
- Site isolation level on 8 GB machines. Default: keep full isolation and measure first.
