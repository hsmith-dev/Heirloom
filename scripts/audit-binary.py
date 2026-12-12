#!/usr/bin/env python3
"""Check that a built OldBrowser .app can be loaded by dyld on OS X 10.10.

Usage: scripts/audit-binary.py <path/to/Chromium.app> [--weak-symbols out.txt]

Checks every Mach-O in the bundle:
  * minimum OS is 10.10, recorded in LC_VERSION_MIN_MACOSX. dyld before 10.14
    doesn't understand LC_BUILD_VERSION and rejects the binary.
  * no load commands that old dyld can't handle: LC_DYLD_CHAINED_FIXUPS and
    LC_DYLD_EXPORTS_TRIE (macOS 12+).
  * every non-weak dylib/framework dependency exists on 10.10 (allowlist below).
  * x86_64 slice present.
Also writes the weak-imported symbols (APIs newer than the deployment target),
so the list can be reviewed against the @available guards.

Exit status 1 if any check fails.
"""
import argparse, os, re, subprocess, sys

# System libraries/frameworks present on OS X 10.10. Anything else must be weak-linked.
OK_ON_1010 = {
    "/usr/lib/libSystem.B.dylib", "/usr/lib/libobjc.A.dylib", "/usr/lib/libc++.1.dylib",
    "/usr/lib/libbsm.0.dylib", "/usr/lib/libresolv.9.dylib", "/usr/lib/libsandbox.1.dylib",
    "/usr/lib/libpmenergy.dylib", "/usr/lib/libz.1.dylib", "/usr/lib/libxml2.2.dylib",
    "/usr/lib/libcups.2.dylib", "/usr/lib/libbz2.1.0.dylib", "/usr/lib/libiconv.2.dylib",
    "/usr/lib/libicucore.A.dylib", "/usr/lib/libpam.2.dylib", "/usr/lib/libsqlite3.dylib",
}
FRAMEWORKS_1010 = {
    "Accelerate", "AppKit", "ApplicationServices", "AudioToolbox", "AudioUnit", "AVFoundation",
    "Carbon", "Cocoa", "CoreAudio", "CoreAudioKit", "CoreBluetooth", "CoreData", "CoreFoundation",
    "CoreGraphics", "CoreLocation", "CoreMedia", "CoreMIDI", "CoreServices", "CoreText",
    "CoreVideo", "CoreWLAN", "DiskArbitration", "Foundation", "GameController", "IOBluetooth",
    "IOKit", "IOSurface", "ImageCaptureCore", "LocalAuthentication", "OpenDirectory", "OpenGL",
    "QuartzCore", "Security", "SecurityInterface", "ServiceManagement", "SystemConfiguration",
    "VideoToolbox", "WebKit", "Quartz", "QuickLook", "MediaAccessibility", "MediaToolbox",
    "PCSC", "CFNetwork", "ImageIO", "Kerberos", "GSS", "NetFS", "OpenCL", "Hypervisor",
    "CryptoTokenKit", "NotificationCenter", "MultipeerConnectivity", "CloudKit",
    "LaunchServices", "HIServices", "Metadata", "OSServices", "SearchKit", "AE", "CarbonCore",
    "FSEvents", "SharedFileList", "DictionaryServices", "ColorSync", "ATS", "PrintCore",
}


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout


def is_macho(path):
    try:
        with open(path, "rb") as f:
            magic = f.read(4)
    except OSError:
        return False
    return magic in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca")


def dep_ok(dep):
    if dep.startswith("@"):  # @rpath/@loader_path: bundled inside the app
        return True
    if dep in OK_ON_1010:
        return True
    m = re.match(r"/System/Library/(?:Private)?Frameworks/(\w+)\.framework/", dep)
    if m and m.group(1) in FRAMEWORKS_1010:
        return True
    return False


def audit(path, weak_syms):
    problems = []
    archs = run("lipo", "-archs", path).split()
    if "x86_64" not in archs:
        return [f"no x86_64 slice ({archs})"]
    lc = run("otool", "-arch", "x86_64", "-l", path)
    cmds = re.findall(r"^\s*cmd (\S+)", lc, re.M)
    if "LC_BUILD_VERSION" in cmds and "LC_VERSION_MIN_MACOSX" not in cmds:
        m = re.search(r"cmd LC_BUILD_VERSION.*?minos (\S+)", lc, re.S)
        problems.append(f"LC_BUILD_VERSION only (minos {m.group(1) if m else '?'}); "
                        "10.10 dyld needs LC_VERSION_MIN_MACOSX")
    m = re.search(r"cmd LC_VERSION_MIN_MACOSX.*?version (\S+)", lc, re.S)
    if m and tuple(map(int, m.group(1).split(".")[:2])) > (10, 10):
        problems.append(f"minimum OS {m.group(1)} > 10.10")
    for bad in ("LC_DYLD_CHAINED_FIXUPS", "LC_DYLD_EXPORTS_TRIE"):
        if bad in cmds:
            problems.append(f"{bad} present (needs macOS 12+ dyld)")
    for block in re.split(r"Load command \d+", lc):
        m = re.search(r"cmd (LC_LOAD_DYLIB|LC_LOAD_WEAK_DYLIB|LC_REEXPORT_DYLIB)\b.*?name (\S+)", block, re.S)
        if m and m.group(1) != "LC_LOAD_WEAK_DYLIB" and not dep_ok(m.group(2)):
            problems.append(f"hard-links {m.group(2)} (missing on 10.10? weak-link it)")
    for line in run("dyld_info", "-arch", "x86_64", "-imports", path).splitlines():
        if "[weak-import]" in line or "weak-import" in line:
            weak_syms.add(line.strip())
    return problems


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("app")
    ap.add_argument("--weak-symbols")
    a = ap.parse_args()
    weak, failed, count = set(), 0, 0
    for root, _, files in os.walk(a.app):
        for f in files:
            p = os.path.join(root, f)
            if os.path.islink(p) or not is_macho(p):
                continue
            count += 1
            probs = audit(p, weak)
            if probs:
                failed += 1
                print(os.path.relpath(p, a.app))
                for pr in probs:
                    print("   ", pr)
    if a.weak_symbols:
        with open(a.weak_symbols, "w") as f:
            f.write("\n".join(sorted(weak)) + "\n")
    print(f"\n{count} Mach-O files checked, {failed} with problems, {len(weak)} weak imports")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
