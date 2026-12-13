# Heirloom

Modern Chromium for vintage Intel Macs running **OS X 10.10 Yosemite** or **10.11 El Capitan**.

Heirloom is Chromium Extended Stable, built with a deployment target of 10.10 and a patch series that adds back the system APIs, GPU paths and sandbox rules those systems need. It gets security updates through its own updater, so an iMac from 2012 can keep using Gmail, YouTube and the rest of today's web with current TLS, root certificates and web platform features.

> **Status:** verified on the build host under forced 10.10/10.11 code paths and Rosetta. Not yet run on a real 10.10/10.11 Mac. The first hardware checks are in `docs/visit-day-test-plan.md`.

## Install

1. Download the newest `Heirloom-<version>.dmg` from [Releases](https://github.com/hsmith-dev/Heirloom/releases).
2. Open it and drag **Heirloom** to Applications.
3. On first launch, right-click the app and choose Open if Gatekeeper objects (the build is signed with Heirloom's own certificate, not an Apple developer identity).
4. If macOS ever asks whether Heirloom may use "Heirloom Safe Storage" in your keychain, choose **Always Allow**. That item holds the key that protects your saved logins.

Heirloom checks for updates a few minutes after launch and every six hours, downloads them in the background, and installs on the next "Relaunch to update" (`chrome://settings/help`). The previous version is kept in `~/Library/Application Support/Heirloom Updater/Previous/` for rollback. Details: `docs/updates.md`.

## What's inside

- `patches/m152/`: the patch series on top of Chromium `152.0.7977.169`, one patch per topic (`series` gives the order).
- `overlay/heirloom/compat/`: a libSystem compatibility shim (`clock_gettime`, `os_unfair_lock`, `__ulock_*`, `UTType` and more), linked into every binary.
- `overlay/heirloom/updater/`: the signed-manifest updater.
- `branding/`: the icon (SVG); `scripts/gen-icons.sh` renders the `.icns` and logos.
- `scripts/`: fetch, apply, build, audit, smoke test, package and publish.
- `docs/`: start with `docs/project-context.md`, `docs/build-notes.md` and `docs/port-status.md`.

Building needs an Apple Silicon or Intel Mac with Xcode 26.5+, about 150 GB of disk and several hours; see `docs/build-notes.md`.

## Why "Heirloom"

An heirloom is something old that you keep because it still works and matters. These machines belong to family. The browser's job is to let them stay useful.

Chromium is a trademark of Google LLC. Heirloom is an independent build and is not affiliated with Google or Apple.
