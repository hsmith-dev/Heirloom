# Updates

Heirloom updates itself from a signed manifest that this repo publishes. Chromium's own updater is Google-only and is not built (`enable_updater = false`).

## How it works in the browser

`overlay/heirloom/updater/`, started from `ChromeBrowserMainPartsMac::PostProfileInit`:

1. Three minutes after launch and every six hours (feature `HeirloomAutoUpdate`, on by default), or when the About page is opened, it fetches `heirloom_update_url` (set in `build/args.release.gn`; `--heirloom-update-url=` overrides it).
2. The manifest is `{"payload": "<json string>", "signature": "<hex>"}`. The Ed25519 signature must verify over the exact payload bytes with the public key compiled into the build. The payload names a Chromium version, an Heirloom build number, the `.dmg` URL and its SHA-256.
3. If `version.build` is newer than the running build (`RunningFullVersion()`, e.g. `152.0.7977.169.1`), the `.dmg` is downloaded with Chromium's network stack (TLS and roots don't depend on the OS), its SHA-256 checked, mounted with `hdiutil`, and the `.app` copied with `ditto` to `~/Library/Application Support/Heirloom Updater/Updates/staged/`. A marker `ready.json` records it, and the quarantine flag is removed so Gatekeeper lets the new copy run.
4. The staged version is pushed to `BuildState`, so the standard Chromium UI takes over: the "Update" chip in the app menu, and "Relaunch to update" on `chrome://settings/help`. The installed-version poller (`get_installed_version_mac.mm`) also reports the staged version, so the chip survives re-polls.
5. "Relaunch" runs Chromium's relauncher process. After the browser has exited, `InstallStagedUpdate()` moves the installed bundle to `~/Library/Application Support/Heirloom Updater/Previous/` and the staged bundle into its place, then launches it. The relauncher is the old binary, already running, so swapping the bundle under it is fine.

Nothing runs with elevated privileges: the install only works where the user can rename the app (in `/Applications` that means an administrator account, the usual case on these iMacs). If the bundle can't be moved, the staged update stays and the old version relaunches; the About page will offer the relaunch again.

## Rollback

The previous version is kept at `~/Library/Application Support/Heirloom Updater/Previous/<App>.app` (one generation). To roll back: quit Heirloom, move that bundle back over the installed one. Within one Chromium milestone the profile stays usable. Across milestones, copy `~/Library/Application Support/Heirloom` aside before upgrading; restoring it is part of the rollback.

On the build host, `dist/` keeps every image: `scripts/package.sh` names them `Heirloom-<chromium version>-<yyyymmdd>.dmg` and never overwrites.

## Publishing a build

```sh
scripts/build.sh && scripts/package.sh                 # audits, signs ad hoc, writes dist/Heirloom-<ver>-<date>.dmg
# upload the .dmg somewhere static over https (a GitHub release of this repo works)
python3 scripts/publish-update.py dist/Heirloom-152.0.7977.169-20261031.dmg \
    --url https://github.com/hsmith-dev/Heirloom/releases/download/v152.0.7977.169-1/Heirloom-152.0.7977.169-20261031.dmg \
    --build 1 --notes "Security fixes from Chromium 152.0.7977.169"
git add updates/appcast.json && git commit -m "Publish 152.0.7977.169 build 1" && git push
```

- `--build` must equal `heirloom_build_number` the image was built with, and must increase for every published image of the same Chromium version.
- The private key is `~/chromium-build/heirloom-update-key.hex` (`scripts/publish-update.py --generate-key` made it; `--show-public-key` prints the value for `heirloom_update_public_key`). **Back it up.** A build in the wild only accepts manifests signed with the key it was built with, so losing the key means hand-installing a build with a new key.
- `scripts/publish-update.py --verify updates/appcast.json` checks a manifest.
- The manifest URL must be the raw file: `https://raw.githubusercontent.com/hsmith-dev/Heirloom/main/updates/appcast.json`. If the repo lives elsewhere, change `heirloom_update_url` in `build/args.release.gn` before building.

## Code signing

Releases are signed by `scripts/package.sh` with the self-signed identity **Heirloom Code Signing** (key, certificate, `.p12` and README in `~/chromium-build/heirloom-codesign/`, imported into the dedicated keychain `~/Library/Keychains/heirloom-codesign.keychain-db`; back the folder up next to the update key). It is not an Apple identity and buys no Gatekeeper trust. What it buys is a **stable designated requirement**: the Keychain item that holds the cookie-encryption key (`Heirloom Safe Storage`) is ACL'd to the app's code requirement, and with ad-hoc signing that requirement changes every build, so every auto-update would prompt "Heirloom wants to use your confidential information…" and a Deny logs the user out of everything. Never sign a release with a different certificate without planning for that prompt. `package.sh` falls back to ad-hoc signing with a warning if the identity is missing. It also forces SHA-1 plus SHA-256 code directories, because 10.10 and early 10.11 only read SHA-1.

## Published builds

| Build | Version | Release | Published | Notes |
|---|---|---|---|---|
| 1 | 152.0.7977.169 | [`v152.0.7977.169-1`](https://github.com/hsmith-dev/Heirloom/releases/tag/v152.0.7977.169-1) | 2026-12-12 | `Heirloom-152.0.7977.169-20261212.dmg`. First Heirloom-branded publication (name, icon, strings); replaces the OldBrowser-named image published under the same tag on 2026-12-11, which nobody installed. Live appcast and dmg verified against the signed manifest from the build host. Not yet installed on any iMac. |
| 2 | 152.0.7977.169 | [`v152.0.7977.169-2`](https://github.com/hsmith-dev/Heirloom/releases/tag/v152.0.7977.169-2) | 2026-12-13 | `Heirloom-152.0.7977.169-20261213.dmg`. Same code as build 1, signed with the "Heirloom Code Signing" identity (stable designated requirement for the Keychain ACL) plus SHA-1/SHA-256 code directories. Current appcast target. |

## Testing on the build host

`scripts/test-update.sh [dist/<image>.dmg]` exercises the staging half end to end: it signs a manifest claiming build N+1 with the real key, serves it and the image over a local https server (`--ignore-certificate-errors`), runs a copy of the packaged app on `chrome://settings/help` (the About page triggers an immediate check; `--allow-chrome-scheme-url` is needed in headless mode) and checks that `~/Library/Application Support/Heirloom Updater/Updates/ready.json` and the staged bundle appear, unquarantined. It refuses to run if that folder already exists and deletes what it created. It found the first real bug (the `hdiutil` options were reordered in front of the verb), so run it after any updater change.

The install half (`InstallStagedUpdate` from the relauncher) can't be driven headless. On the iMac: About page shows "Nearly up to date", click Relaunch, then check the version/build and that `~/Library/Application Support/Heirloom Updater/Previous/` holds the old bundle and a README (see `docs/visit-day-test-plan.md`).
