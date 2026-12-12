# overlay/

Brand-new files that `scripts/apply-patches.sh` copies into `<checkout>/src/` at the same relative paths. Changes to existing upstream files belong in `patches/`, not here.

- `oldbrowser/compat/`: implementations of libSystem functions missing on 10.10/10.11 (`clock_gettime`, `getentropy`, `os_unfair_lock_*`, `__ulock_wait`/`__ulock_wake` and others; `compat_mac.c`, linked into every binary through `patches/m152/0000-oldbrowser-compat-hook.patch`), framework C shims (`compat_frameworks.c`), generated string constants (`compat_constants*.{c,m}`, from `scripts/gen-compat-constants.py`) and the ObjC backfill plus the `UTType` class (`compat_objc.m`), the last three attached to `//base`. `scripts/test-compat.sh` runs the `*_test.*` files under Rosetta; they aren't copied into the checkout.
- `oldbrowser/updater/`: the OldBrowser updater (signed-manifest check, download, staging, install on relaunch). Wired into Chromium by `patches/m152/0020-oldbrowser-updater.patch`; see `docs/updates.md`.
