# Port Status: Chromium 152 on OS X 10.10/10.11

Last updated: 2026-12-12. Target: `152.0.7977.169` (Extended Stable, 2026-10-15; moved from .149 on 2026-10-31, 38 security fixes), x86_64, `mac_deployment_target = "10.10"`.

## Milestone (2026-09-30)

**First complete build** of Chromium 152.0.7977.149 targeting OS X 10.10: `out/Release/Heirloom.app` (543 MB). `audit-binary.py`: all 11 Mach-O files carry `LC_VERSION_MIN_MACOSX 10.10`, with no chained fixups or exports trie. The only finding was a hard link to `libpmsample`/`libpmenergy` (private, unused), which are now weak-linked. 1,879 weak imports are listed in `dist/weak-imports.txt`. **Not yet run on 10.10.**

**Smoke-tested on the build host** (x86_64 under Rosetta, `scripts/smoke-test.sh`), with `HEIRLOOM_FAKE_MACOS_VERSION=101006` and `101106` forcing the 10.10/10.11 paths: kqueue Mach port sets, the WaitableEvent slow watch list, WaitMany, and the **10.10 branches of the sandbox profiles** compiled and enforced by the real macOS sandbox. Results:
- Pages load and JavaScript runs; timers are accurate; Web Workers (threads plus IPC) work.
- HTTPS works: example.com, **YouTube** and **Gmail**, which redirects to Google sign-in as expected.
- **YouTube plays video with `avc1` (H.264) + Opus**, confirming the `HeirloomPreferH264` feature. MSE reports H.264 supported and VP9/AV1 unsupported.

Rosetta-only workarounds used in the test (not needed on Intel): `--js-flags=--jitless` (Rosetta wedges on V8 JIT code) and `--disable-stack-profiler` (Rosetta asserts on thread-state sampling).

What this doesn't prove: real 10.10/10.11 system libraries and missing symbols (dyld), the real 10.10 SBPL compiler, the OpenGL/ANGLE GPU path, VideoToolbox hardware decode, and performance. Those need the iMacs, or the Xcode 7.3.1 SDK for the symbol check.

## Audit (2026-10-31)

A full pass over the shim, the patch series and the built binary, with two new checks. **Still not run on 10.10/10.11 hardware.**

### Launch blockers found and fixed

| Finding | Why it mattered | Fix |
|---|---|---|
| `__ulock_wait` / `__ulock_wake` (10.12) were **strong imports** of the framework: libc++'s `std::atomic::wait`/`notify` calls them (`third_party/libc++/src/src/atomic.cpp`). | dyld refuses to load the framework on 10.10/10.11: "Symbol not found". The app would never have started. | Emulated in `compat_mac.c` with a hashed table of condition variables (spurious wakeups allowed by contract; every wake broadcasts). Unit-tested. |
| `task_create_identity_token` / `task_identity_token_get_task_port` (macOS 11) strong imports from Crashpad, in the framework and `chrome_crashpad_handler`. | Same dyld failure. | Stubs in `compat_mac.c` returning `KERN_NOT_SUPPORTED`; Crashpad only calls them inside `__builtin_available(macOS 11.3)` checks or when a message carries a token. |
| `+[CBCentralManager authorization]` (10.15) called unguarded from `device/bluetooth`. | Unrecognized selector: crash on any Bluetooth adapter query (WebAuthn/caBLE during Google sign-in). | `@available(10.15)` guard, "allowed" before that. |
| `MTLCopyAllDevicesWithObserver` (10.13) called unguarded at GPU process start. | NULL weak import called: GPU process crash. | Guarded. |
| `nw_browser_*` (10.15) for mDNS discovery (Cast, printers) called unguarded. | NULL weak import called when discovery starts (Cast's starts at launch). | Guarded; no local discovery below 10.15. |
| `clonefile` (10.12) in the code-sign clone manager. | NULL weak import. | Guarded; reports failure, which the caller handles. |
| CoreMIDI UMP API (11.0) behind the default-on `kMidiMacUmp` feature. | NULL weak imports when a page uses Web MIDI. | UMP only on 11+, else the PacketList path. |

### Crashes in normal use found and fixed (ObjC backfill, `compat_objc.m`)

Each of these is an unguarded method call that would raise "unrecognized selector" on 10.10 or 10.11. They were confirmed by recompiling the affected files with `-Wunguarded-availability` (`unguarded-report.py` on a fresh log); the earlier backlog had gone stale.

- **Every browser window**: `NSTitlebarAccessoryViewController.hidden` (10.12) is set in the window's init. Backfilled (hides the view).
- **Window state saving**: `-[NSKeyedArchiver initRequiringSecureCoding:]`/`encodedData` (10.13). Backfilled.
- **Every copy to the clipboard**: `-[NSPasteboard prepareForNewContentsWithOptions:]` (10.12). Backfilled as `clearContents`.
- **Startup**: `+[NSWindow setAllowsAutomaticWindowTabbing:]` (10.12) in `applicationWillFinishLaunching:`; `NSColor.controlAccentColor` and `unemphasizedSelectedContentBackgroundColor` (10.14) when renderer theme colours load. Backfilled.
- **Downloads**: `NSProgress.fileOperationKind`/`fileURL`/`throughput`/`estimatedTimeRemaining` (10.13) for the Dock progress. Backfilled through `userInfo`, which is what Apple's implementation does.
- **File dialogs**: `+[NSTextField labelWithString:]` (10.12) and `NSView` layout anchors (10.11) in the save-dialog accessory view. Anchors are backfilled with a small (view, attribute) stand-in that builds `NSLayoutConstraint`s.
- **Menus with icons / "New" badges**: `-[NSTextAttachment image]`/`bounds` (10.11). Backfilled via an `NSTextAttachmentCell`.
- **Fullscreen**: immersive fullscreen (M152's only mode for tabbed windows) uses `toolbarStyle`, `titlebarSeparatorStyle` (11.0) and `NSScreen.safeAreaInsets` (12.0). `WindowFeatureController::UsesImmersiveFullscreenMode()` now returns false below macOS 11, so the classic `FullscreenToolbarController` path is used (it still exists upstream).
- **Installing from the .dmg**: `+[NSTask launchedTaskWithExecutableURL:…]` (10.13). Backfilled.
- **Default browser, open-with, Services menu**: `-[NSWorkspace setDefaultApplicationAtURL:…]` (12.0), `URLsForApplicationsToOpenURL:` (12.0), `openURL:configuration:completionHandler:` (10.15), `iconForContentType:` (11.0). Backfilled on LaunchServices.
- **Camera / mic / location**: `+[AVCaptureDevice authorizationStatusForMediaType:]` (10.14, always granted before), `isPortraitEffectSupported` (12.0), `-[CLLocationManager requestWhenInUseAuthorization]` (10.15). Backfilled.
- Misc: `NSDictionary`/`NSArray` `…WithContentsOfURL:error:`/`writeToURL:error:` (10.13), `-[NSURLSession getAllTasksWithCompletionHandler:]` (10.11), `-[NSHTTPURLResponse valueForHTTPHeaderField:]` (10.15), `-[NSWindow windowTitlebarLayoutDirection]` (10.12), `performWindowDragWithEvent:` (10.11, no-op), touch bar setters (10.12.2, no-op), `accessibilityDisplayShouldReduceMotion` (10.12).

### `UTType` (macOS 11): the clipboard/drag-and-drop gap, closed

About twenty files in `ui/base/clipboard`, `ui/base/dragdrop`, `content/browser/web_contents`, `components/remote_cocoa` and `chrome/browser` use the UniformTypeIdentifiers `UTType` class and its constants (`UTTypeImage`, `UTTypeUTF8PlainText`, …) directly. On 10.10/10.11 the class reference is nil and the constants NULL, so pasting an image or dragging a file would misbehave or crash. Instead of patching every site, `compat_objc.m` now **defines the `UTType` class itself**, as a thin wrapper over the LaunchServices UTType C functions (10.3+), plus the constants (asm-labelled so the SDK's `const` declarations don't conflict). The linker binds every `[UTType …]` reference in the image to this definition, so the code runs unchanged. Covered by `scripts/test-compat.sh` (which also checks the class is no longer imported from the framework). The class is registered with the runtime as `OBUTType`; asm aliases name the `_OBJC_CLASS_$_UTType` linker symbols, so Chromium's references bind to it without a second runtime class called `UTType` (on a macOS 11+ build host that duplicate made the runtime warn in every process and `isKindOfClass:` ambiguous). The test fails if the duplicate-class warning returns.

### GPU: Metal was going to crash, not fall back

ANGLE's Metal backend checks the machine model (iMac needs 17,1 or newer, so the 2012/2013 and 21.5-inch 2015 iMacs were already excluded) and then probes the device with `-[MTLDevice supportsFamily:]`, which is **10.15+** (unrecognized selector on 10.11), after calling `MTLCreateSystemDefaultDevice()`, which is a **NULL weak import on 10.10**. New GPU driver bug list entry **9001** sets `disable_metal` below 10.14. That alone was not enough: the smoke test's `--use-angle=gl` pass showed `gl_factory_mac.cc` only allows ANGLE **Metal and SwiftShader**, and `gl_display_initializer.cc` derives the display list from that allowed list, so with Metal disabled the GPU process could only fall to SwiftShader (software compositing, no WebGL). `GetAllowedGLImplementations()` now also lists ANGLE **OpenGL**, which makes the display order Metal, OpenGL (CGL, compiled in via `angle_enable_cgl`), OpenGL ES; `GLDisplayEGL::InitializeDisplay` tries them in turn ("trying next display type"). M152 still carries the Mac ANGLE-OpenGL code paths (IOSurface backing, CA layer tree backpressure fences, GPU-switch notifications), so nothing else changed. The smoke test's `--use-angle=gl` pass checks that the GPU process comes up on an `ANGLE (` OpenGL renderer with hardware compositing (it failed before this change: "Requested GL implementation (gl=egl-angle,angle=opengl) not found in allowed implementations"). Software-rendering entries 190/191 are unchanged.

Running on that backend then surfaced three more OpenGL-only gaps, all fixed:
- **IOSurface texture target.** `SharedImageFactory` hardcoded `GL_TEXTURE_2D` for IOSurface-backed shared images (Metal binds IOSurfaces as 2D textures), but ANGLE's CGL backend can only bind them as **`GL_TEXTURE_RECTANGLE`** (`DisplayCGL` reports `EGL_TEXTURE_RECTANGLE_ANGLE`, and `ScopedEGLSurfaceIOSurface` rejects the mismatch: "eglBindTexImage requires 2D, got: 3553", then "Failed to create ScopedEGLSurfaceIOSurface" and every raster/composite into an IOSurface failed). The target is now chosen from the ANGLE backend (`TextureTargetForIOSurfaces()` in `shared_image_factory.cc`) and reaches clients through the existing `SharedImageCapabilities::texture_target_for_io_surfaces`; the service, Skia (`GetGrBackendTexture`), viz, media and Blink consumers all still handle the rectangle target, as they did when Chromium shipped this configuration for 10.13 (up to M117).
- **10-bit IOSurfaces.** `chromium_image_ar30` is gated to 10.13+ (the `l10r` pixel formats are 10.13+), as Chromium Legacy did.
- **Metal device query.** `ImageTransportSurfaceOverlayMacEGL` asked ANGLE for its Metal device on every surface; on OpenGL that is `EGL_BAD_ATTRIBUTE`, logged at ERROR level each time. Now Metal-only.

On this host the OpenGL pass is limited: Apple's OpenGL-on-Metal layer under Rosetta aborts the GPU process as soon as Ganesh rasters a tile into a rectangle-textured IOSurface ("buildPipelineState failed", a Metal assertion inside Apple's GL), while compositing into the same IOSurfaces, WebGL and video work. The smoke test therefore adds `--disable-gpu-rasterization` for that pass; the shipped build keeps GPU raster on, because 10.10/10.11 drivers are unrelated code and Chromium ran exactly this path on them for years. Software-rendering entry 190 already turns GPU raster off on Intel GPUs up to 10.11, so only the NVIDIA iMacs would use it; the visit-day plan has the fallback flag.

### Keychain: the rename surfaced the cookie-key prompt (2026-12-12)

The first smoke test of the Heirloom-branded build failed every network check: `https://example.com` sent its request and never got a response, while `fetch()` from a page and the component updater worked. The netlog showed the main-frame `URL_REQUEST` stopping right after `COMPUTED_PRIVACY_MODE`, before the HTTP cache and stream request, i.e. while waiting for the cookie store. Cookie-bearing requests need OSCrypt's key, which on Mac is the Keychain item `"<product> Safe Storage"`. The rename changed that from `Chromium Safe Storage` (present on the host since September, trusted) to `Heirloom Safe Storage` (absent). Creating it from a headless app blocks on a Keychain dialog nothing can answer, so the network service waited forever. `--use-mock-keychain` confirmed it (pages load) and is now part of the host-only flag set in `smoke-test.sh` and `test-update.sh`.

On the iMacs the same mechanism means: first launch creates the item silently (the creating app gets access); any later build signed with a *different* code requirement prompts "Heirloom wants to use your confidential information stored in 'Heirloom Safe Storage'" (Allow / Always Allow / Deny), and Deny loses every cookie, including the Gmail session. Ad-hoc signatures change with every build, so every auto-update would prompt. Decision: sign releases with a self-signed, long-lived "Heirloom Code Signing" identity (`~/chromium-build/heirloom-codesign/`, `package.sh`), whose designated requirement (`identifier ... and certificate leaf = H"..."`) is stable across builds, so "Always Allow" sticks. Gatekeeper treatment is unchanged (unidentified developer, right-click Open once). `package.sh` also forces `--digest-algorithm=sha1,sha256`: 10.10 and 10.11.0-10.11.3 only understand SHA-1 code directories, and the previous ad-hoc images had none.

### Updater: first end-to-end run on the host

`scripts/test-update.sh` (local https server, signed build-2 manifest, packaged app copy) found that staging never worked: `base::CommandLine(argv)` had reordered `hdiutil attach -nobrowse …` into `hdiutil -nobrowse attach …`. Fixed by passing argv verbatim; manifest fetch, Ed25519 check, download, SHA-256, mount, `ditto`, quarantine strip and `ready.json` now all pass on the host, and the About page reports "Nearly up to date! Relaunch". The relaunch/install half is reviewed but only testable on the iMacs. Also fixed: Chromium's "you'll need macOS 13 or later" banner (`ObsoleteSystem::IsObsoleteNowOrSoon`) is off, since Heirloom ships its own updates for exactly those systems.

### Strong-import audit (new, closes backlog item 4)

`scripts/fetch-sdk-stubs.sh` downloads the 10.10 and 10.11 SDK `.tbd` stubs (community archive of Apple's SDKs, kept in `~/chromium-build/sdk-stubs`). `scripts/strong-import-audit.py` checks every non-weak import of every Mach-O in the bundle against the stub that dyld would bind it from, following re-exports. `package.sh` runs it. On the 2026-09-30 build it reported exactly the five symbols above; on this build it reports none. `pthread_chdir_np`/`pthread_fchdir_np` are private and not in the stubs; Chromium relied on them on 10.10 (M79–M87), so they're allowlisted.

### Decisions recorded

- **GPU process sandbox** (`gpu.sb`): Chromium Legacy's blanket `(allow sysctl-read)` is kept **only below 10.12**, where Legacy tested it; the explicit sysctl lists apply elsewhere. To be tightened once hardware tests show which names the GPU process really reads.
- **`common.sb`**: `(allow process-info-pidinfo (target self))` is gated to 10.13+ (the operation doesn't exist earlier) rather than removed.
- **Dropped from the series**: Chromium Legacy's re-added `third_party/mozilla` (Camino pasteboard helpers), `third_party/apple_apsl/cssmapplePriv.h` and blink's `core_text_font_format_support.*`. Nothing in M152 referenced them.
- `check-sbpl-vocab.py` is clean for `common/renderer/gpu/audio.sb`. `network.sb` reports 16 words (`socket-domain`, `local`, `remote`, …) only because Legacy's reference set has no `network.sb`; that profile is Legacy's verbatim, so this is a gap in the checker, not a known problem.

### Still open after this audit

- Everything above is verified by compiler, unit tests under Rosetta and the smoke test, **not on the iMacs**. The visit-day plan now checks the backfilled paths explicitly (copy/paste, file dialog, download progress, fullscreen).
- `NSAccessibilityCustomAction` (10.13) and `AXCustomContent` (11.0): the accessibility code builds arrays from nil objects there. Only reached when VoiceOver on 10.13+ asks, so left alone; worth a guard if VoiceOver is used on the iMacs.
- Gamepad haptics (`GCController.haptics`, 11.0) and `productCategory` (10.15) are unguarded; only reached with a game controller attached.
- Web notifications: M152 only has the `UNUserNotificationCenter` (10.14) backend. The class is nil on 10.10/10.11, so requesting notification permission never completes (no crash). A feature-off path or an `NSUserNotification` backend is future work.
- The Keychain ACL behaviour (Always Allow surviving an update under the self-signed identity, SHA-1 code directory accepted by 10.10) is reasoned from documentation, not yet observed on 10.10/10.11. The visit plan checks it.
- ANGLE OpenGL on the real GPUs (Kepler/Haswell/Broadwell drivers on 10.10/10.11) is untested; `--use-angle=gl` under Rosetta on the host is the proxy, and it cannot exercise GPU rasterization (Apple's GL-on-Metal layer aborts there, see the GPU section). If pages render black or garbled on an NVIDIA iMac, `--disable-gpu-rasterization` is the first thing to try.

## Done (on the build host)

| Area | What | Verified by |
|---|---|---|
| Toolchain | SDK 26.5 from the Command Line Tools; `-faligned-allocation`; every framework weak-linked when the minimum OS is 10.x | gn gen; the linker-driver helper unit-checked |
| libSystem gaps | `overlay/heirloom/compat`: `clock_gettime*`, `getentropy`, `os_unfair_lock_*`, `aligned_alloc`, `timingsafe_bcmp`, `utimensat`, `futimens` | `scripts/test-compat.sh` (x86_64 under Rosetta: clocks, entropy, 4-thread lock stress, file times) |
| Binary loadability | `scripts/audit-binary.py`: `LC_VERSION_MIN_MACOSX` 10.10, no chained fixups or exports trie, no hard links to missing libraries | Validated on known-good (10.10) and known-bad (13.0) binaries |
| Sandbox | `common/gpu/renderer/audio.sb` ported on top of Chromium Legacy's 10.10-tested profiles. Fixed a GPU-profile bug (a Metal cache helper called on 10.10, where it's undefined). Compiled-profile caching disabled below 10.13. | `scripts/check-sbpl-vocab.py`: 0 identifiers reachable on 10.10/10.11 outside the 10.10-proven vocabulary |
| Event loop | `MessagePumpKqueue`: Mach port-set mode below 10.12 (a kqueue can't watch single receive rights). The wakeup message is drained manually. The spurious-timer flag is correct below 10.14. | Compiles. **To do:** run under Rosetta with `HEIRLOOM_FORCE_MACH_PORT_SET=1` |
| WaitableEvent | Slow watch list below 10.12, so manual-reset watchers are run by `Signal()`. This fixes a latent Chromium Legacy bug where they were never run. `WaitMany` uses port sets on 10.10 and dispatch on 10.11. | Compiles. **To do:** base_unittests under Rosetta with forced modes |
| Logging | `base/logging.cc` and `sandbox_logging.cc`: `os_log` on 10.12+, ASL below. `abort_report_np` weak-imported. | Compiles |
| perfetto | Missing `<mach/task.h>` in its <10.12 path; `os_signpost` is guarded (10.14+) | Compiles |
| **Startup crash** | `base::mac::MacOSVersion()` did `kern.osproductversion` sysctl `.value()`, but that sysctl only exists from 10.13.4, so **every process crashed on 10.10/10.11**. It now falls back to `kern.osrelease` (Darwin 14.x → 10.10.x). `IsVirtualMachine()` no longer PCHECKs the missing `kern.hv_vmm_present`. | Compiles; logic unit-checkable |
| Private SPIs (strong imports) | `abort_report_np` and `posix_spawnattr_set_csm_np` are defined in the compat shim. `responsibility_spawnattrs_setdisclaim`, `responsibility_get_pid_responsible_for_pid`, `CGFontRenderingGetFontSmoothingDisabled`, `CGSSetDenyWindowServerConnections` and `CTFontDescriptorIsSystemUIFont` are weak-imported and null-checked. | Swept every `extern "C"` declaration in mac sources |
| Data symbols | `kIOMainPortDefault` is defined in the shim. Pasteboard constants 10.13+ (`NSPasteboardTypeURL`/`FileURL`) and `UTTypeSVG` are replaced with their UTI string literals. | compat test |
| base | NSWorkspace 10.15 launch APIs fall back to the 10.6/10.10 `launchApplicationAtURL:`/`openURLs:…options:` calls. `posix_spawn` chdir uses `pthread_chdir_np` below 10.15. CSM flags are 11+ only. Thermal state is 10.10.3+. Frame decode works without `pthread_stack_frame_decode_np`. About 14 stale legacy base changes were reverted (a buggy port leak in `scoped_mach_port`, obsolete 10.7–10.9 workarounds). | Compiles |
| Skia | `CGColorSpaceCopyICCData` → `CopyICCProfile` below 10.12; the `kCTFontVariationAxesAttribute` weak constant is guarded; CGColor sRGB matching goes through NSColor on 10.10 | `patches/m152/deps/skia.patch` |
| YouTube | `HeirloomPreferH264` feature (on by default): VP9/AV1 are reported unsupported, so sites serve H.264, which VideoToolbox hardware-decodes on 2012–2015 GPUs. Turn it off with `--disable-features=HeirloomPreferH264`. | Code path covers `canPlayType`, MSE `isTypeSupported`, MediaCapabilities and WebCodecs |
| GPU lists | New software-rendering entries: 190 (Intel on 10.11 and earlier: no GPU raster/2D canvas, from legacy entry 151) and 191 (below 10.13: no WebGPU/Skia Graphite, so Ganesh over ANGLE-GL). ANGLE picks Metal and falls back to its CGL/OpenGL backend, which carries its own Apple/Intel/NVIDIA workarounds. | JSON validated against `gpu_feature_type.h` |

## Policy: no unreviewed Chromium Legacy code (decided 2026-09-30)

Legacy changes that "applied cleanly" to 152 kept breaking the build. They're 127-era code using APIs upstream has since removed (`StringPiece`, `NativeLibraryOptions`, old drag-and-drop and clipboard APIs). Some were outright wrong: `scoped_mach_port.cc` leaked a port on every call, and legacy's WaitableEvent watch list never fired. So **167 unreviewed carry-over files were reverted to upstream** (listed in `docs/research/legacy-carryovers-reverted-2026-09-30.txt`, and still available in `patches/legacy-127/` for reference).

The m152 series now contains only:
- changes written or reviewed in this port
- the sandbox profiles, validated by `check-sbpl-vocab.py`

Anything else 10.10/10.11 needs gets added from compiler warnings (`unguarded-report.py`), the binary audit, or hardware test results. Legacy's version is consulted as a reference each time.

## Remaining backlog

1. **Build to completion** and clear the `-Wunguarded-availability(-new)` warnings. They're collected per build into `~/chromium-build/unguarded.tsv`.
2. **About 200 legacy conflict files** reverted to upstream. The reference versions are in `~/chromium-build/port-reference/conflict/`, triaged by area in `triage.tsv`. The high-value ones are the runtime behaviour the compiler can't see:
   - `ui/base/clipboard` (44 files): UTType (11.0+) vs the old pasteboard types
   - `components/remote_cocoa`, `content/app_shim_remote_cocoa`: window and NSView APIs
   - `gpu/config` driver bug and software rendering lists: workarounds for 2012–2015 GPUs
   - `base/process/launch_mac.cc`, `base/mac/launch_application.mm`: process spawning
   - `base/allocator/partition_allocator` pieces (PA-as-malloc is off, so lower priority)
3. **31 files missing upstream.** The legacy intent has to be found in their replacements.
4. ~~**Strong-import audit.**~~ Done 2026-10-31: `scripts/strong-import-audit.py` with the SDK stubs; see the audit section.
5. **Graphics:** Metal is disabled below 10.14 (driver bug list entry 9001) and ANGLE OpenGL is an allowed implementation again (`gl_factory_mac.cc`), so those systems composite over CGL. Test on the hardware; `--use-angle=gl` under Rosetta is the host-side proxy and passes.
6. **YouTube:** an H.264-preferring media policy (h264ify-style) for GPUs without VP9/AV1 hardware decode.
7. **Branding, packaging.** The updater exists since 2026-10-31 (`docs/updates.md`): signed manifest, background download and staging, install on relaunch, one previous version kept. First use on hardware pending. Name, bundle id, in-app product name and profile directory are Heirloom's since 2026-12-11 (`0021-branding.patch`: `BRANDING`, `IDS_PRODUCT_NAME`/`IDS_SHORT_PRODUCT_NAME` in `chromium_strings.grd`, `product_dir_name` in `chrome_paths_mac.mm`). Icon since 2026-12-12: a brass pocket-watch medallion with a globe face (`branding/heirloom-app.svg`, rendered by `scripts/gen-icons.sh` into `overlay/chrome/app/theme/heirloom/mac/app.icns`, hand-written with the `icp4/icp5/icp6/ic07-ic14` types 10.10 reads, plus the About-page logos and an "Heirloom" wordmark under `default_{100,200}_percent/heirloom/`). `0021-branding.patch` points `chrome/BUILD.gn`, `theme_resources.grd` and the Info.plists at them and drops Chromium's asset catalog so macOS 11+ also shows app.icns. The Chromium-branded UI strings now say Heirloom too: every "Chromium" inside `<message>` bodies in `chrome/app/chromium_strings.grd`, `settings_chromium_strings.grdp`, `password_manager_ui_strings.grdp` and 17 `components/`, `extensions/` and `ui/` string files ("Relaunch Chromium to finish updating", "Set Chromium as your default browser", about 970 in all; `desc` attributes untouched); "The Chromium Authors" and "ChromiumOS" were kept. English only: the `.xtb` translations keep their ids for the old text, and the grd has `fallback_to_english`, so other UI languages show the English string for these messages.
8. **Next upstream base (decided 2026-12-11).** 152.0.7977.169 is the last 152 tag; Extended Stable moved to 154, then 156 (156.0.8078.149 on 2026-12-08), and M160 becomes the extended base in early January 2027. Decision: skip 156 and rebase the m152 series straight to the M160 Extended Stable tag in January, then ship it through the updater as build 1 of the new series. Build 1 of 152 was published on 2026-12-11 (`docs/updates.md`).
