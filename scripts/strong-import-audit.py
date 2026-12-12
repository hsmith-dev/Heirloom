#!/usr/bin/env python3
"""Check that every strong (non-weak) import of each Mach-O in the app exists
on OS X 10.10/10.11, using the SDK stub (.tbd) files of those releases.

Usage: strong-import-audit.py <Chromium.app> [--stubs ~/chromium-build/sdk-stubs]

For each binary, every import that is not weak must be exported by the
library dyld binds it from ("(from X)" in `dyld_info -imports`), following the
library's re-exports. Otherwise dyld on the old OS refuses to load the binary
("Symbol not found"). This closes the gap audit-binary.py can't cover:
symbols that aren't availability-annotated (they'd be strong imports, not
weak) but are missing on 10.10, such as __ulock_wait (10.12) or
task_create_identity_token (11.0).

The stubs come from the MacOSX10.10.sdk / MacOSX10.11.sdk directories (Xcode
6.x/7.x). scripts/fetch-sdk-stubs.sh downloads them. Private libraries aren't
in the SDK; their imports are listed separately for a manual check.

Exit status 1 if any strong import is missing.
"""
import argparse, glob, os, re, subprocess, sys

# Private libSystem symbols that aren't in the SDK stubs but exist on 10.10
# (used by Chromium's own code; see base/process/launch_mac.cc).
KNOWN_PRIVATE = {"_pthread_chdir_np", "_pthread_fchdir_np"}


def parse_tbd(path):
    """Yield (install_name, symbols, reexports) for x86_64 from a TBD file."""
    try:
        text = open(path, errors="replace").read()
    except OSError:  # dangling symlink in the stub tree
        return
    for doc in re.split(r"^---(?:\s*!tapi-tbd-v\d)?\s*$", text, flags=re.M):
        m = re.search(r"^install-name:\s*(\S+)", doc, re.M)
        if not m:
            continue
        syms, reex = set(), set()
        for block in re.split(r"\n  - ", doc)[1:]:
            am = re.match(r"archs:\s*\[([^\]]*)\]", block)
            if am and "x86_64" not in am.group(1):
                continue

            def items(key):
                for lm in re.finditer(r"%s:\s*\[([^\]]*)\]" % key, block):
                    for s in lm.group(1).replace("\n", " ").split(","):
                        s = s.strip().strip("'\"")
                        if s:
                            yield s

            for key in ("symbols", "weak-def-symbols", "thread-local-symbols"):
                syms |= set(items(key))
            for c in items("objc-classes"):
                c = c[1:] if c.startswith("_") else c
                syms |= {"_OBJC_CLASS_$_" + c, "_OBJC_METACLASS_$_" + c}
            for c in items("objc-ivars"):
                syms.add("_OBJC_IVAR_$_" + (c[1:] if c.startswith("_") else c))
            reex |= set(items("re-exports"))
        yield m.group(1), syms, reex


def load_sdk(sdk):
    libs = {}
    paths = glob.glob(os.path.join(sdk, "usr/lib/**/*.tbd"), recursive=True) + \
        glob.glob(os.path.join(sdk, "System/Library/Frameworks/**/*.tbd"), recursive=True)
    for p in paths:
        for name, syms, reex in parse_tbd(p):
            s, r = libs.setdefault(name, (set(), set()))
            s |= syms
            r |= reex
    short = {}
    for name in libs:
        base = os.path.basename(name)
        short.setdefault(base.split(".")[0], name)
        short.setdefault(base, name)
    return libs, short


def closure(libs, name, seen=None):
    seen = seen or set()
    if name in seen or name not in libs:
        return seen
    seen.add(name)
    for r in libs[name][1]:
        closure(libs, r, seen)
    return seen


def is_macho(path):
    try:
        with open(path, "rb") as f:
            return f.read(4) in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca")
    except OSError:
        return False


def audit(app, sdk):
    libs, short = load_sdk(sdk)
    if not libs:
        print(f"no .tbd stubs under {sdk}")
        return 1
    missing_total = 0
    for root, _, files in os.walk(app):
        for f in files:
            p = os.path.join(root, f)
            if os.path.islink(p) or not is_macho(p):
                continue
            out = subprocess.run(["dyld_info", "-arch", "x86_64", "-imports", p],
                                 capture_output=True, text=True).stdout
            bad, private = [], set()
            for line in out.splitlines():
                m = re.match(r"\s+(\S+)\s+\(from ([^)]+)\)(.*)", line)
                if not m:
                    continue
                sym, lib, rest = m.groups()
                if "weak-import" in rest or lib.startswith("@") or sym in KNOWN_PRIVATE:
                    continue
                name = short.get(lib)
                if name is None:
                    private.add(lib)
                    continue
                if not any(sym in libs[n][0] for n in closure(libs, name)):
                    bad.append((sym, lib))
            rel = os.path.relpath(p, app)
            if bad:
                missing_total += len(bad)
                print(f"{rel}: {len(bad)} strong imports missing on {os.path.basename(sdk)}")
                for sym, lib in sorted(bad):
                    print(f"    {sym}  (from {lib})")
            if private:
                print(f"{rel}: imports from libraries not in the SDK (check by hand): "
                      + ", ".join(sorted(private)))
    print(f"{os.path.basename(sdk)}: {missing_total} missing strong imports")
    return 1 if missing_total else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("app")
    ap.add_argument("--stubs", default=os.path.expanduser("~/chromium-build/sdk-stubs"))
    a = ap.parse_args()
    sdks = sorted(glob.glob(os.path.join(a.stubs, "MacOSX10.1[01].sdk")))
    if not sdks:
        print(f"No MacOSX10.10.sdk/MacOSX10.11.sdk under {a.stubs}; run scripts/fetch-sdk-stubs.sh")
        return 2
    return max(audit(a.app, sdk) for sdk in sdks)


if __name__ == "__main__":
    sys.exit(main())
