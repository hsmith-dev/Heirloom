#!/usr/bin/env python3
"""Turn a build log into the 10.10 porting backlog.

Usage: unguarded-report.py <build.log> [out.tsv]

Collects every -Wunguarded-availability(-new) warning, drops duplicates (one
header can warn in hundreds of translation units) and drops symbols that
overlay/oldbrowser/compat already provides. Writes file, line, symbol and
introduced-in version as TSV, then prints a summary by directory and by
symbol. Also lists compile errors, for completeness.
"""
import collections, re, sys

# Provided by overlay/oldbrowser/compat: the linker binds them locally, so the
# warning is harmless there.
COMPAT = {
    "clock_gettime", "clock_getres", "clock_gettime_nsec_np", "getentropy",
    "os_unfair_lock", "os_unfair_lock_s", "os_unfair_lock_lock",
    "os_unfair_lock_unlock", "os_unfair_lock_trylock",
    "os_unfair_lock_lock_with_options", "os_unfair_lock_assert_owner",
    "os_unfair_lock_assert_not_owner", "aligned_alloc", "timingsafe_bcmp",
    "utimensat", "futimens", "kIOMainPortDefault",
    # Enum constants that are plain integers (no symbol to resolve).
    "_CLOCK_REALTIME", "_CLOCK_MONOTONIC", "_CLOCK_MONOTONIC_RAW",
    "_CLOCK_MONOTONIC_RAW_APPROX", "_CLOCK_UPTIME_RAW", "_CLOCK_UPTIME_RAW_APPROX",
    "_CLOCK_PROCESS_CPUTIME_ID", "_CLOCK_THREAD_CPUTIME_ID",
}

# Plus everything overlay/oldbrowser/compat defines: generated string
# constants, OB_EXPORT'ed C functions and data (including asm-labelled UTType
# constants), and every selector the ObjC backfill installs.
_COMPAT_DIR = __import__("os").path.join(
    __import__("os").path.dirname(__import__("os").path.abspath(__file__)),
    "..", "overlay", "oldbrowser", "compat")
for _f in ("compat_constants.c", "compat_constants_objc.m", "compat_mac.c",
           "compat_frameworks.c", "compat_objc.m"):
    try:
        _src = open(__import__("os").path.join(_COMPAT_DIR, _f)).read()
    except OSError:
        continue
    COMPAT |= set(re.findall(r"const (?:\w+\s+)?(\w+) = ", _src))
    COMPAT |= set(re.findall(r"OB_EXPORT\s+[^;(]*?\b(\w+)\s*\(", _src))     # functions
    COMPAT |= set(re.findall(r"__asm__\(\"_(\w+)\"\)", _src))               # asm-labelled data
    COMPAT |= set(re.findall(r"OB_UTTYPE_CONSTANT\((\w+)\)", _src))
    COMPAT |= set(re.findall(r"@selector\(([^)]+)\)", _src))                   # backfilled methods
    if "@implementation UTType" in _src:
        COMPAT.add("UTType")

ANSI = re.compile(r"\x1b\[[0-9;]*m")
WARN = re.compile(r"^(?:\.+(?=\.\./))?(?:\.\./)*(?P<file>[^:\s]+):(?P<line>\d+):\d+: warning: "
                  r"'(?P<sym>[^']+)' is only available on macOS (?P<ver>[\d.]+) or newer "
                  r"\[-Wunguarded-availability(?:-new)?\]")
ERR = re.compile(r"^(?:\.+(?=\.\./))?(?:\.\./)*(?P<file>[^:\s]+):(?P<line>\d+):\d+: error: (?P<msg>.*)")


NOTE = re.compile(r"note: '(?P<sym>[^']+)' has been marked as being introduced in macOS [\d.]+ here")
DECL = re.compile(r"^(?P<path>\S+?):(?P<line>\d+):\d+: note: '")
BUILD_DIR = __import__("os").path.expanduser("~/chromium-build/chromium/src/out/Release")


def classify(decl_path, decl_line, sym=""):
    """Runtime risk of using a declaration: 'call' (function or ObjC method:
    crashes when missing), 'class' (weak class ref; messaging nil is a no-op
    but results are nil), 'data' (weak variable: NULL), or 'type' (protocol,
    typedef or enum constant: compile-time only, harmless)."""
    import os
    path = decl_path if os.path.isabs(decl_path) else os.path.join(BUILD_DIR, decl_path)
    try:
        lines = open(path, errors="replace").read().splitlines()
    except OSError:
        return "unknown"
    text = lines[decl_line - 1] if 0 < decl_line <= len(lines) else ""
    t = text.strip()
    if "@protocol" in t:
        return "type"
    if "@interface" in t:
        return "class"
    if re.search(r"^\s*%s\s*(=[^;]*)?,?\s*($|API_|__API_|NS_|CF_|MTL_|//)" % re.escape(sym.split(":")[0]), text):
        return "type"  # enumerator
    if t.startswith("@protocol") or t.startswith("typedef") or "NS_ENUM" in t or "NS_OPTIONS" in t:
        return "type"
    if t.startswith("@interface") or t.startswith("@class"):
        return "class"
    if t.startswith("-") or t.startswith("+") or t.startswith("@property"):
        return "call"
    if re.match(r"^[A-Za-z_]\w*\s*(=.*)?,?\s*(API_|__API_|NS_|CF_|AVAILABLE|//|$)", t):
        return "type"  # enumerator
    name = sym.split(":")[0]
    if name and re.search(r"\b%s\s*\(" % re.escape(name), t):
        return "call"
    if name and re.search(r"\bconst\b.*\b%s\b" % re.escape(name), t):
        return "data"
    if "(" in t and not re.search(r"\bconst\b", t):
        return "call"
    if "extern" in t or "const" in t:
        return "data"
    return "unknown"


_SDK_TEXT = None


def classify_by_sdk(sym):
    """Fallback when clang's note wasn't found: look the name up in the SDK."""
    global _SDK_TEXT
    import glob, os
    if _SDK_TEXT is None:
        sdk = "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk/System/Library/Frameworks"
        _SDK_TEXT = "\n".join(open(h, errors="replace").read()
                               for h in glob.glob(sdk + "/*.framework/Headers/*.h"))
    n = re.escape(sym.split(":")[0])
    if re.search(r"@protocol\s+%s\b" % n, _SDK_TEXT) or re.search(r"typedef\b[^;]*\b%s\s*;" % n, _SDK_TEXT):
        return "type"
    if re.search(r"^\s*%s\s*(=[^;\n]*)?,?\s*(//.*)?$" % n, _SDK_TEXT, re.M) or \
       re.search(r"^\s*%s\s*(=[^;\n]*)?,?\s*(API_|NS_|CF_|MTL_|__API)" % n, _SDK_TEXT, re.M):
        return "type"
    if re.search(r"@interface\s+%s\b" % n, _SDK_TEXT):
        return "class"
    return "unknown"


def main():
    text = ANSI.sub("", open(sys.argv[1], errors="replace").read().replace("\r", "\n"))
    hits, errors = set(), set()
    lines = text.splitlines()
    for i, line in enumerate(lines):
        m = WARN.match(line)
        if m and m["sym"] not in COMPAT and not m["file"].startswith("gen/"):
            kind = "unknown"
            for j in range(i + 1, min(i + 12, len(lines))):
                n = NOTE.search(lines[j])
                if n and n["sym"] == m["sym"]:
                    d = DECL.match(lines[j].lstrip("."))
                    if d:
                        kind = classify(d["path"], int(d["line"]), m["sym"])
                    break
            if kind == "unknown":
                kind = classify_by_sdk(m["sym"])
            hits.add((m["file"], int(m["line"]), m["sym"], m["ver"], kind))
        e = ERR.match(line)
        if e:
            errors.add((e["file"], int(e["line"]), e["msg"]))
    rows = sorted(hits)
    if len(sys.argv) > 2:
        with open(sys.argv[2], "w") as f:
            f.write("file\tline\tsymbol\tintroduced\tkind\n")
            for r in rows:
                f.write("\t".join(map(str, r)) + "\n")
    by_kind = collections.Counter(r[4] for r in rows)
    print("by risk kind: " + ", ".join(f"{k}={v}" for k, v in by_kind.most_common()))
    rows_risky = [r for r in rows if r[4] in ("call", "data", "class", "unknown")]
    by_dir = collections.Counter("/".join(r[0].split("/")[:2]) for r in rows_risky)
    by_sym = collections.Counter(f"{r[2]} ({r[3]}, {r[4]})" for r in rows_risky)
    print(f"{len(rows)} unguarded call sites in {len({r[0] for r in rows})} files")
    print(f"\nrisky (call/data/class/unknown): {len(rows_risky)}; by directory:")
    for k, v in by_dir.most_common(30):
        print(f"  {v:4}  {k}")
    print("\nmost common symbols:")
    for k, v in by_sym.most_common(30):
        print(f"  {v:4}  {k}")
    if errors:
        print(f"\n{len(errors)} distinct compile errors:")
        for f, l, msg in sorted(errors)[:40]:
            print(f"  {f}:{l}: {msg[:110]}")


if __name__ == "__main__":
    main()
