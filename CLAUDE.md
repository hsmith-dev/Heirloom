# Heirloom

Modern Chromium for OS X 10.10 / 10.11 (Intel), maintained as a patch series on top of a pinned upstream Chromium tag. Background and decisions: `docs/project-context.md`.

## Layout
- `patches/<series>/`: a patch series, grouped by topic and applied in `series` order, plus `deps/<dep>.patch` for third_party deps. Apply it with `scripts/apply-patches.sh`.
  - `patches/legacy-127/` is Chromium Legacy's delta, extracted verbatim against upstream `816b55a` (127.0.6510.0). It's the baseline we rebase forward from.
- `scripts/`: environment setup, source fetch, patch apply/refresh, build, and deploy-to-test-Mac.
- `overlay/`: brand-new files copied into `src/` (the `heirloom/compat` libSystem shim, the `heirloom/updater` updater, and the icon assets under `chrome/app/theme/`).
- `branding/`: the icon SVG sources; `scripts/gen-icons.sh` renders them into `overlay/`.
- `updates/appcast.json`: the signed update manifest the shipped browsers poll (`scripts/publish-update.py`, `docs/updates.md`). `dist/` (gitignored) keeps every built image.
- `docs/`: project knowledge for BMAD. Planning output goes to `_bmad-output/`. **Read `docs/build-notes.md` and `docs/port-status.md` first.**

## Workflow
- Edit in `~/chromium-build/chromium/src`, then run `python3 scripts/export-patches.py patches/m152 ~/chromium-build/chromium/src 152.0.7977.169` to regenerate the topic patches. Dependency changes go in `patches/m152/deps/<dep>.patch` by hand.
- Build with `scripts/build.sh`. Check with `scripts/audit-binary.py <Heirloom.app>`, `scripts/strong-import-audit.py <Heirloom.app>` (needs `scripts/fetch-sdk-stubs.sh` once), `scripts/test-compat.sh`, `scripts/smoke-test.sh`, `scripts/check-sbpl-vocab.py` and, after updater changes, `scripts/test-update.sh`.
- Never port a legacy conflict by auto-merge alone: auto-merged code can compile and still be semantically wrong (see the kqueue pump history in `docs/port-status.md`).
- The Chromium checkout lives **outside** this repo (default `~/chromium-build/src`) and is never committed.

## Rules
- Every API newer than 10.10 needs an availability check plus a fallback, or a clean feature-off path.
- Prefer small, topic-scoped patches. Don't lump unrelated fixes into one patch.
- Anything that lowers security (site isolation, sandbox) must be an explicit, documented decision.
- Use BMAD skills (`/bmad-help`) for planning. Stories live in `_bmad-output/implementation-artifacts`.
