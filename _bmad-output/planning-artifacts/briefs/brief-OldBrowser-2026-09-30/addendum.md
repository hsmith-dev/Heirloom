# Addendum: OldBrowser Brief

Detail for the PRD and architecture. Raw data is in `docs/research/`.

## Chromium Legacy baseline (measured 2026-09-30)

- Repo: `blueboxd/chromium-legacy`, branch `master.lion`. It's a GitHub fork of `chromium/chromium`.
- **True upstream base:** `816b55a32ef6` = Chromium **127.0.6510.0** (2024-05-29). The legacy tree is `51f5e07802b5`.
- **Trap:** the head commit's parent `c452319764` ("Try to merge … 0c92bebf") has two parents but **changed 0 files**. `git merge-base` against upstream would wrongly report April 2025. Always diff `816b55a..51f5e07`.
- The delta is 491 files (44 added, 447 modified), +12,738/−4,916. DEPS pins are unchanged. Full list: `docs/research/chromium-legacy-127-changed-files.tsv`.
- Biggest areas:
  - `ui/base/clipboard` (42)
  - `chrome/browser/ui` (37)
  - `components/remote_cocoa/app_shim` (18)
  - `ui/base/cocoa` (16)
  - `third_party/mozilla` (15)
  - `third_party/blink/renderer` (14)
  - `content/browser` (14)
  - `remoting/host` (13)
  - `device/fido` (13)
  - `services/shape_detection` (12)
  - `base` (≈45 in total, including `base/threading/atomic.c`, the waitable_event/message_pump kqueue rewrites, and logging via asl rather than os_log)
  - GPU driver-bug and software-rendering lists (≈500 lines of workarounds)
  - sandbox `.sb` profiles
- Build-system changes: `compiler_deterministic` is disabled, `-faligned-allocation` is added, several warnings are relaxed, and there are libtool tweaks.
- Host setup they used: macOS 14 host and SDK, with `GameController.framework` headers patched (`handlerQueue`/`queue` changed from `strong` to `assign`). They built with `.gclient` `checkout_pgo_profiles: False`. Their args.gn gist wasn't publicly retrievable, so we'll reconstruct it.
- Known limitations on our targets, per their README: GPU compositing works on 10.10/10.11 (it's only force-disabled on 10.8/10.9), menus and sheets have no shadow, and scrollbars don't auto-hide without GPU compositing.

## Forked dependencies (each diffed against the last upstream merged into it)

| Dep | Own commits | Net diff | Relevance to 10.10/10.11 |
|---|---|---|---|
| skia (`for-lion`) | 29 | 12 files, +930/−194 | CoreText/CG API fallbacks. Some may be 10.7–10.9 only, to be triaged. |
| libc++ | 2 | 1 file, +56/−3 | **Needed:** avoid `clock_gettime` on ≤10.11 |
| boringssl | 2 | 2 files, +40/−1 | **Needed:** avoid `getentropy` on ≤10.11 |
| dawn | 7 | 3 files, +39/−11 | Guards `MTLDevice hasUnifiedMemory`/`supportsFamily` (10.15+ APIs) |
| angle | 3 | 3 files, +14/−9 | Build fixes |
| webrtc | 1 | 2 files, +144/−58 | Screen capturer for 10.7. Probably droppable for 10.10+. |
| swiftshader | 1 | 1 line | Trivial |
| vulkan_memory_allocator | (history noise) | 1 line | Trivial |

Details: `docs/research/chromium-legacy-dep-forks.md`. Implication: apart from Skia, the dependency patches are tiny. They can live in our patch series (`patches/deps/<dep>/`) and be applied after `gclient sync`, so we don't need to maintain 8 GitHub forks.

## Options considered and rejected

- **Upgrade macOS via OpenCore Legacy Patcher to Sequoia and use official Chrome.** Technically easiest. Rejected by the user: the OS may need to stay put (old apps, familiarity).
- **Official upgrade to Catalina/Monterey.** Chrome has already dropped both, so a fork would still be needed. Rejected together with the option above.
- **Fork upstream Chromium from scratch.** It throws away Chromium Legacy's roughly 3 years of shim work. Rejected.
- **Revive Chromium Legacy's merge-based fork as-is.** That model is what stalled. Replaced by a patch series.

## Hardware notes (verify on visit)

- 2012 iMac (Kepler): GT 640M–680MX. 2013 iMac: GT 750M–780M or Iris Pro 5200. 2015 iMac: Iris 6100/Iris Pro 6200 or R9 M380–M395.
- All of them are Metal-capable on 10.11. None has VP9/AV1 hardware decode. H.264 goes through VideoToolbox.
- Collect on the visit: `system_profiler SPHardwareDataType SPDisplaysDataType SPStorageDataType; sw_vers`, plus HDD vs SSD for each machine.

## Host facts

- Apple Silicon, 18 cores, 48 GB, about 1.6 TB free, macOS 27.
- `/Applications/Xcode.app` is installed, but `xcode-select` points to CommandLineTools. The fix is `sudo xcode-select -s /Applications/Xcode.app`.
- Analysis checkouts (blobless, small): `~/chromium-build/legacy-analysis`, `~/chromium-build/dep-forks/*`.
