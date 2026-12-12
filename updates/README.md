# updates/

`appcast.json` is the signed update manifest the shipped browsers poll (see `docs/updates.md`). It is written by `scripts/publish-update.py` and must only ever be changed through that script: the browser rejects any manifest whose Ed25519 signature doesn't verify with the key compiled into the build.

The file is served raw from this repository (`oldbrowser_update_url` in `build/args.release.gn`), so publishing a build is: upload the `.dmg`, run the script with its URL, commit, push.
