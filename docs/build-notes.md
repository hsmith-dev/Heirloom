# Build Notes

These were found the hard way on the build host (Apple Silicon, macOS 27.0.1, Xcode 27.0). Keep this file current.

## Quick start

```sh
scripts/setup-build-env.sh                  # depot_tools + checkout (first time only)
scripts/apply-patches.sh patches/m152       # overlay/ + src patches + deps/ patches
scripts/build.sh                            # gn gen + autoninja -k 0 chrome
python3 scripts/audit-binary.py ~/chromium-build/chromium/src/out/Release/Heirloom.app
scripts/test-compat.sh                      # compat shim unit test (x86_64, runs under Rosetta)
scripts/fetch-sdk-stubs.sh                  # once: 10.10/10.11 SDK stubs for the strong-import audit
python3 scripts/strong-import-audit.py ~/chromium-build/chromium/src/out/Release/Heirloom.app
```

## Host gotchas

| Problem | Fix |
|---|---|
| `xcode-select` points to the Command Line Tools, so `xcodebuild` fails | Scripts export `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. No sudo needed. |
| SDK 27 breaks M152: lld can't parse the new `arm64e.x1` TAPI targets, and there are mach header changes | Build against **MacOSX26.5.sdk from the Command Line Tools** (the version M152 officially targets). `build.sh` symlinks it into `out/Release/sdk/oldbrowser/` (directory name kept across the rename so the objects stay reusable), because gn rejects SDK paths outside the build dir. |
| `third_party/litert/src` checkout fails with "remote end hung up" | It's really `git-lfs: command not found`. Run `brew install git-lfs && git lfs install --skip-repo`. |
| gclient sync stalls for an hour or more on googlesource shallow fetches | Data is still flowing, just slowly. Use `-j 8` and retry. Remove `_bad_scm/` between retries. |
| x86_64 test binaries fail with "Bad CPU type" | macOS 27 doesn't ship Rosetta by default. Run `softwareupdate --install-rosetta --agree-to-license`. |
| `gclient sync` stops with "You have uncommitted changes" in `src/third_party/skia` (or perfetto) | Our `patches/m152/deps/*.patch` are applied in those checkouts. Before a sync: export the series, `git checkout -- .` in `src` **and in each patched dep**, then sync and re-apply with `scripts/apply-patches.sh`. |
| Edited a file under `overlay/` but the build didn't change | The build compiles the **copy in `src/heirloom/`**, which `scripts/apply-patches.sh` makes. After editing `overlay/…`, copy the file into `src/` (or rerun apply-patches) before building. `scripts/test-compat.sh` builds from `overlay/` directly, so it can pass while the app is stale. |
| First launch after a relink takes 30-60 s under Rosetta, and CDP connections are refused until then | Rosetta translates the new 200 MB framework on first run. `smoke-test.sh` retries the DevTools connection; when driving the app by hand, poll `http://127.0.0.1:<port>/json/version` before talking to it. |
| GPU process aborts with "buildPipelineState failed … getBuiltinRenderPipelineStateFromDescriptor" when forcing `--use-angle=gl` | That is Apple's OpenGL-on-Metal layer under Rosetta, not Chromium: it cannot build the pipeline Ganesh needs to raster into a rectangle-textured IOSurface. Add `--disable-gpu-rasterization` on the host (the smoke test does). Compositing, WebGL and video on ANGLE OpenGL still get exercised; real Intel/NVIDIA drivers on 10.10/10.11 are different code. |
| A tool run through `base::CommandLine(argv)` gets its arguments reordered (`hdiutil -nobrowse attach …`) | `base::CommandLine` parses `-x` arguments as switches and emits them before plain arguments. For external tools use the `std::vector<std::string>` overload of `base::GetAppOutputWithExitCode` (what `heirloom/updater` does now). |
| Moving to a new Chromium tag | `git fetch --depth 1 origin tag <tag> && git checkout <tag>` in `src`, revert as above, `gclient sync -D --no-history --nohooks -j 8 && gclient runhooks`, re-apply the series, build. The .149 → .169 bump touched 195 upstream files and 5 DEPS rolls with no conflicts in our series. |
- **Dropping a `bundle_data` leaves the old file in the bundle.** After 0021 removed Chromium's `Assets.car` from `Heirloom.app`, the incremental build kept the stale copy in `out/Release`; `package.sh` deletes it from the staged copy, and a clean `out/` won't have it.
- **Headless runs hang on every cookie-bearing navigation (requests sent, no response; `fetch()` works).** The network service is waiting for OSCrypt's key, i.e. for the Keychain prompt on the `"Heirloom Safe Storage"` item, which headless can't show. Pass `--use-mock-keychain` (the test scripts do). Diagnosis route that found it: `--log-net-log`, then look where the main-frame `URL_REQUEST` stops; `COMPUTED_PRIVACY_MODE` as the last event means "cookie store", not network.
- **Smoke test "FAIL … dyld: Library not loaded: /opt/homebrew/…"** is the host's Node, not the browser: the CDP helper scripts run under Homebrew's `node`, and a `brew upgrade` of one of its dependencies (simdjson, 2026-12-12) leaves `node` unable to start. `node -e 1` shows it; `brew reinstall node` fixes it. The app's own binaries never link anything outside `/System` and `/usr/lib` (`audit-binary.py` flags it).
- **Blanket renames hit upstream.** The 2026-12-11 OldBrowser→Heirloom rename was a case-sensitive sed over every file mentioning the old token. Upstream has three files that legitimately contain it (`cc/input/browser_controls_offset_manager.{cc,h}` has `UpdateOldBrowserControlsParams`, and a blink perf-test URL list has `oldbrowsers/`); they showed up as an unexpected `0012-blink.patch` and `0099-unsorted.patch` on export and were reverted with `git checkout`. After any mass edit, run `export-patches.py` and treat new patch files as a red flag.

## Porting approach (M127 → M152)

- `patches/legacy-127/` is Chromium Legacy's delta, extracted verbatim.
- `scripts/rebase-series.py` 3-way-applied it onto 152 file by file:
  - about 200 files clean
  - 49 merged automatically
  - about 200 conflicts, reverted to upstream and kept for reference in `~/chromium-build/port-reference/conflict/`
  - 31 files that no longer exist upstream (`missing-files.tsv`)
- The result is `patches/m152/`, now applied on `152.0.7977.169` (a point bump from .149 on 2026-10-31: 5 DEPS rolls, no conflicts). It's built with `mac_deployment_target = "10.10"`. `-Wunguarded-availability` warnings, compile errors and the binary audit drive the remaining work. Legacy's conflicted versions serve as a reference, not something to apply.

## Mechanisms (prefer these over per-call-site patches)

1. **`overlay/heirloom/compat`**: implements libSystem functions missing on 10.10/10.11 (`clock_gettime*`, `getentropy`, `os_unfair_lock_*`, `aligned_alloc`, `timingsafe_bcmp`, `utimensat`, `futimens`). It's linked into every binary via `//build/config:common_deps`. It covers libc++, BoringSSL, Rust std, PartitionAlloc and abseil in one place, so Chromium Legacy's libc++ and BoringSSL forks aren't needed. It must not allocate or call dlsym, because PartitionAlloc calls the locks during malloc.
1b. **Framework backfill** (also in `overlay/heirloom/compat`):
   - `compat_frameworks.c`: C functions newer than 10.10, emulated with 10.10 APIs (`CGColorSpaceCopyICCData`, `CVBufferCopyAttachment`, `SecTrustEvaluateWithError`, ...) or reporting "unsupported" (SecKey 10.12 APIs, HEVC). Never shadow something 10.11 really implements, such as Metal.
   - `compat_objc.m`: at load time, adds missing ObjC methods to AppKit/Foundation classes, **only when absent**. Examples are `-[NSString localizedUppercaseString]`, `NSScreen` refresh/EDR properties, `+[NSFont systemFontOfSize:weight:]`, `NSTitlebarAccessoryViewController.hidden`, `NSProgress` file properties, `NSWorkspace` open/default-handler methods and the `NSView` layout anchors (a small stand-in class builds the `NSLayoutConstraint`s). It also defines the `NSFontWeight*` and a few AX string constants, and **the whole `UTType` class** (macOS 11) over the LaunchServices UTType C API, with its object constants (`UTTypeImage`, …) as asm-labelled globals. Backfills that newer Foundation routes its own code through (`NSTextAttachment` init, `NSKeyedArchiver` init) are add-if-absent only, never forced.
   - `compat_constants.c and compat_constants_objc.m`: **generated** by `scripts/gen-compat-constants.py` from the build's warning list. Each string constant newer than 10.10 is defined with the value this host's frameworks export (for example `kCVImageBufferTransferFunction_sRGB = "IEC_sRGB"`). Rerun it whenever the warning list grows.
   - Everything above is exercised by `scripts/test-compat.sh` under Rosetta. `HEIRLOOM_FORCE_BACKFILL=1` forces the ObjC implementations over Apple's so they actually run on a modern host.
2. **Weak framework linking** (`build/toolchain/apple/linker_driver.py`): when the minimum OS is 10.x, every `-framework` becomes `-weak_framework`, so dyld on 10.10 doesn't refuse to load because Metal, UserNotifications, UniformTypeIdentifiers or others are missing.
3. **`-faligned-allocation`** for C++ when targeting 10.x. Chromium's bundled libc++abi provides aligned new/delete.
4. **Dependency patches** in `patches/m152/deps/<dep>.patch` (the `perfetto` patch is a missing `<mach/task.h>` in its pre-10.12 code path).
5. **Build args** (`build/args.release.gn`): PartitionAlloc-as-malloc and BackupRefPtr are off (following Chromium Legacy); remoting and Widevine are off; proprietary codecs are on for YouTube's H.264.

## Helper-app stubs must link only libSystem and libsandbox

`chrome/tools/build/mac/verify_dynamic_libraries.py` enforces this. Two consequences:
- Framework-level compat code lives in `//heirloom/compat:compat_frameworks`, which hangs off `//base` rather than `common_deps`.
- **Don't use `@available`/`__builtin_available` in code linked into the stubs**, such as `sandbox/mac` seatbelt. Below a 10.15 deployment target, clang implements the check through CoreFoundation and auto-links it. Use a `kern.osrelease` sysctl check instead (see `sandbox_logging.cc`).

## Strong-import audit

`audit-binary.py` can't see symbols that are *not* availability-annotated but missing on 10.10: they're ordinary strong imports, and dyld fails with "Symbol not found" at launch. `scripts/strong-import-audit.py` closes that gap by checking every non-weak import of every Mach-O against the 10.10 and 10.11 SDK `.tbd` stubs (`scripts/fetch-sdk-stubs.sh`, ~30 MB in `~/chromium-build/sdk-stubs`), following each library's re-exports. `package.sh` runs it when the stubs are present. It found `__ulock_wait`/`__ulock_wake` (libc++ atomics) and Crashpad's `task_create_identity_token`, all now provided by `compat_mac.c`. Private symbols aren't in the stubs; the script lists those libraries for a manual check and allowlists `pthread_chdir_np`.

## Working the warning backlog

`python3 scripts/unguarded-report.py ~/chromium-build/build-N.log ~/chromium-build/unguarded.tsv` classifies every `-Wunguarded-availability` hit by runtime risk:
- **call**: a function or ObjC method that crashes if missing. Fix it with the compat shim or backfill, or with an `@available` guard at the call site.
- **data**: a weak constant (NULL on 10.10). Fix it with `gen-compat-constants.py`.
- **class**: a weak class reference, so messages go to nil. Usually benign; check what the nil result does.
- **type**: a protocol, typedef or enum value. Compile-time only, so ignore it.

Clang only counts code **inside** `if (@available(...)) { ... }` as guarded. An early-return `else` doesn't silence the warning, so put the new-API code inside the block.

The report drops every symbol `overlay/heirloom/compat` provides (generated constants, `OB_EXPORT` functions, asm-labelled data, `@selector(...)` backfills, `UTType`). **The list goes stale as soon as a file is patched**: a warning stays in the old log until the file is recompiled. To refresh it for a set of files, `touch` them, build their `.o` targets (`ninja -t targets all | grep file.o`) and run the report on that log. `gen-compat-constants.py` keeps the constants already generated, so it can be rerun on any (partial) report.

## Verification without the iMacs

- `scripts/audit-binary.py` checks every Mach-O for `LC_VERSION_MIN_MACOSX` 10.10 (dyld before 10.14 can't read `LC_BUILD_VERSION`), no chained fixups or exports trie (macOS 12+), and no hard links to libraries missing on 10.10. It also lists weak-imported symbols. It was validated against a known-good 10.10 binary and a known-bad macOS 13 one.
- `scripts/strong-import-audit.py` closes the gap above: it diffs every non-weak import against the 10.10 and 10.11 SDK `.tbd` stubs (`scripts/fetch-sdk-stubs.sh` downloads them once). 0 missing on both is the bar; `package.sh` runs it when the stubs are present.
- `scripts/smoke-test.sh 101006` drives the x86_64 app under Rosetta with the 10.10 runtime paths forced on. Its last pass forces ANGLE's OpenGL backend (`--use-gl=angle --use-angle=gl`), the hardware path 10.10-10.13 end up on, and checks the GPU process comes up on it with GPU compositing, WebGL and YouTube playback. What the host cannot prove: GPU rasterization on ANGLE OpenGL (see the gotcha above) and the real drivers' behaviour.
