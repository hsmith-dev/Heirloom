# Updates

OldBrowser updates itself from a signed manifest that this repo publishes. Chromium's own updater is Google-only and is not built (`enable_updater = false`).

## How it works in the browser

`overlay/oldbrowser/updater/`, started from `ChromeBrowserMainPartsMac::PostProfileInit`:

1. Three minutes after launch and every six hours (feature `OldBrowserAutoUpdate`, on by default), or when the About page is opened, it fetches `oldbrowser_update_url` (set in `build/args.release.gn`; `--oldbrowser-update-url=` overrides it).
2. The manifest is `{"payload": "<json string>", "signature": "<hex>"}`. The Ed25519 signature must verify over the exact payload bytes with the public key compiled into the build. The payload names a Chromium version, an OldBrowser build number, the `.dmg` URL and its SHA-256.
3. If `version.build` is newer than the running build (`RunningFullVersion()`, e.g. `152.0.7977.169.1`), the `.dmg` is downloaded with Chromium's network stack (TLS and roots don't depend on the OS), its SHA-256 checked, mounted with `hdiutil`, and the `.app` copied with `ditto` to `~/Library/Application Support/OldBrowser/Updates/staged/`. A marker `ready.json` records it, and the quarantine flag is removed so Gatekeeper lets the new copy run.
4. The staged version is pushed to `BuildState`, so the standard Chromium UI takes over: the "Update" chip in the app menu, and "Relaunch to update" on `chrome://settings/help`. The installed-version poller (`get_installed_version_mac.mm`) also reports the staged version, so the chip survives re-polls.
5. "Relaunch" runs Chromium's relauncher process. After the browser has exited, `InstallStagedUpdate()` moves the installed bundle to `~/Library/Application Support/OldBrowser/Previous/` and the staged bundle into its place, then launches it. The relauncher is the old binary, already running, so swapping the bundle under it is fine.

Nothing runs with elevated privileges: the install only works where the user can rename the app (in `/Applications` that means an administrator account, the usual case on these iMacs). If the bundle can't be moved, the staged update stays and the old version relaunches; the About page will offer the relaunch again.

## Rollback

The previous version is kept at `~/Library/Application Support/OldBrowser/Previous/<App>.app` (one generation). To roll back: quit OldBrowser, move that bundle back over the installed one. Within one Chromium milestone the profile stays usable. Across milestones, copy `~/Library/Application Support/Chromium` aside before upgrading; restoring it is part of the rollback.

On the build host, `dist/` keeps every image: `scripts/package.sh` names them `OldBrowser-<chromium version>-<yyyymmdd>.dmg` and never overwrites.

## Publishing a build

```sh
scripts/build.sh && scripts/package.sh                 # audits, signs ad hoc, writes dist/OldBrowser-<ver>-<date>.dmg
# upload the .dmg somewhere static over https (a GitHub release of this repo works)
python3 scripts/publish-update.py dist/OldBrowser-152.0.7977.169-20261031.dmg \
    --url https://github.com/hsmith-dev/OldBrowser/releases/download/v152.0.7977.169-1/OldBrowser-152.0.7977.169-20261031.dmg \
    --build 1 --notes "Security fixes from Chromium 152.0.7977.169"
git add updates/appcast.json && git commit -m "Publish 152.0.7977.169 build 1" && git push
```

- `--build` must equal `oldbrowser_build_number` the image was built with, and must increase for every published image of the same Chromium version.
- The private key is `~/chromium-build/oldbrowser-update-key.hex` (`scripts/publish-update.py --generate-key` made it; `--show-public-key` prints the value for `oldbrowser_update_public_key`). **Back it up.** A build in the wild only accepts manifests signed with the key it was built with, so losing the key means hand-installing a build with a new key.
- `scripts/publish-update.py --verify updates/appcast.json` checks a manifest.
- The manifest URL must be the raw file: `https://raw.githubusercontent.com/hsmith-dev/OldBrowser/main/updates/appcast.json`. If the repo lives elsewhere, change `oldbrowser_update_url` in `build/args.release.gn` before building.

## Published builds

| Build | Version | Release | Published | Notes |
|---|---|---|---|---|
| 1 | 152.0.7977.169 | [`v152.0.7977.169-1`](https://github.com/hsmith-dev/OldBrowser/releases/tag/v152.0.7977.169-1) | 2026-12-11 | First publication. Live appcast and dmg verified against the signed manifest (sha256, size) from the build host. Not yet installed on any iMac. |

## Testing on the build host

`scripts/test-update.sh [dist/<image>.dmg]` exercises the staging half end to end: it signs a manifest claiming build N+1 with the real key, serves it and the image over a local https server (`--ignore-certificate-errors`), runs a copy of the packaged app on `chrome://settings/help` (the About page triggers an immediate check; `--allow-chrome-scheme-url` is needed in headless mode) and checks that `~/Library/Application Support/OldBrowser/Updates/ready.json` and the staged bundle appear, unquarantined. It refuses to run if that folder already exists and deletes what it created. It found the first real bug (the `hdiutil` options were reordered in front of the verb), so run it after any updater change.

The install half (`InstallStagedUpdate` from the relauncher) can't be driven headless. On the iMac: About page shows "Nearly up to date", click Relaunch, then check the version/build and that `~/Library/Application Support/OldBrowser/Previous/` holds the old bundle and a README (see `docs/visit-day-test-plan.md`).
