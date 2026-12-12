#!/usr/bin/env python3
"""Generate overlay/oldbrowser/compat/compat_constants.c and compat_constants_objc.m: string constants
newer than OS X 10.10, defined with their real values.

Usage: gen-compat-constants.py <unguarded.tsv> [<sdk>]

On 10.10 a weak-imported string constant such as
kCVImageBufferTransferFunction_sRGB (10.13) is NULL, and passing it to
CFEqual/CFDictionaryGetValue crashes. These constants are fixed strings that
the frameworks compare by value, so defining them in our own image, with the
exact value this host's frameworks export, is equivalent on every OS and binds
every reference locally.

Steps:
  1. Take symbol names from the -Wunguarded-availability report.
  2. Keep those declared in the SDK as `const CFStringRef NAME` (C) or
     `NSString* const NAME` / typedef'd string enums (ObjC).
  3. Compile and run a probe on this host that prints each value.
  4. Emit definitions. Anything unresolved is reported and skipped.
"""
import os, re, subprocess, sys, tempfile

SDK = sys.argv[2] if len(sys.argv) > 2 else "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(REPO, "overlay/oldbrowser/compat")

# Framework umbrella headers to search and include in the probe.
FRAMEWORKS = ["CoreFoundation", "CoreVideo", "CoreMedia", "CoreGraphics", "CoreText",
              "ImageIO", "IOSurface", "Security", "VideoToolbox", "AudioToolbox",
              "AVFoundation", "AppKit", "Foundation", "QuartzCore", "Metal", "IOKit",
              "ApplicationServices", "CoreServices", "UserNotifications", "Vision",
              "GameController", "CoreImage", "AuthenticationServices"]


def sdk_declared_type(name, headers_text):
    n = re.escape(name)
    # Nullability/export macros that can sit between the type and the name.
    macros = r"(?:(?:_Nonnull|_Nullable|__nonnull|[A-Z][A-Z0-9_]*)\s+)*"
    # C: `const CFStringRef CV_NONNULL kFoo`, or a CFStringRef typedef such as
    # SecKeyAlgorithm or CFStringRef-backed enums.
    if re.search(r"\bconst\s+(?:CFStringRef|SecKeyAlgorithm)\s+" + macros + n + r"\b", headers_text):
        return "CFStringRef"
    if re.search(r"\b(?:CFStringRef|SecKeyAlgorithm)\s+const\s+" + macros + n + r"\b", headers_text):
        return "CFStringRef"
    # ObjC: `NSString * const Foo` or a string typedef (NSPasteboardType, AVCaptureDeviceType, ...).
    # Typedef'd string constants declared without `const` (NSPasteboardName, ...).
    if re.search(r"\b(?:NSPasteboardName|NSPasteboardType|MTLDeviceNotificationName)\s+" + macros + n + r"\b",
                 headers_text):
        return "NSString"
    if re.search(r"\b(?:NSString\s*\*|NS\w+(?:Type|Key|Name|Domain|Kind)|MTL\w+Name|NSAttributedStringKey|"
                 r"NSNotificationName|AV\w+(?:Type|Key)|UN\w+(?:Key|Identifier)|"
                 r"VNBarcodeSymbology|GCHapticsLocality|CHHaptic\w*ID|CHHapticEventType|"
                 r"CIDetectorType|UTTagClass)\s*" + macros + r"const\s+" + macros + n + r"\b",
                 headers_text):
        return "NSString"
    return None


def main():
    rows = [l.split("\t") for l in open(sys.argv[1]).read().splitlines()[1:] if l]
    # Constants already generated stay: unguarded-report.py drops symbols the
    # shim provides, so a fresh report no longer lists them.
    existing = set()
    for f in ("compat_constants.c", "compat_constants_objc.m"):
        try:
            existing |= set(re.findall(r"const (?:\w+\s+)?(\w+) = ", open(os.path.join(OUT_DIR, f)).read()))
        except OSError:
            pass
    rows += [["", "", n] for n in existing]
    names = sorted({r[2] for r in rows if re.match(
        r"^k[A-Z]|^NS[A-Z]\w*(Key|Type|Name|Attribute|Notification|Domain)\w*$|^AV\w+(Key|Type)\w*$|"
        r"^UN\w+(Key|Identifier)$|^VNBarcodeSymbology\w+$|^GCHapticsLocality\w+$|^CHHaptic\w+$|"
        r"^CIDetectorType\w+$|^ASWebAuthenticationSessionErrorDomain$|^MTLDevice\w+Notification$", r[2])})
    headers = []
    for fw in FRAMEWORKS:
        d = os.path.join(SDK, "System/Library/Frameworks", fw + ".framework", "Headers")
        for root, _, files in os.walk(d):
            headers += [os.path.join(root, f) for f in files if f.endswith(".h")]
    text = "\n".join(open(h, errors="replace").read() for h in headers)
    c_syms, objc_syms, skipped = [], [], []
    names = [n for n in names if not n.startswith("UTTagClass")]  # defined in compat_objc.m
    for n in names:
        t = sdk_declared_type(n, text)
        (c_syms if t == "CFStringRef" else objc_syms if t == "NSString" else skipped).append(n)

    tmp = tempfile.mkdtemp()
    probe = os.path.join(tmp, "probe.m")
    with open(probe, "w") as f:
        f.write("#import <Foundation/Foundation.h>\n")
        umbrella = {"IOKit": "IOKitLib"}
        for fw in FRAMEWORKS:
            f.write(f"#import <{fw}/{umbrella.get(fw, fw)}.h>\n")
        f.write("int main(void) {\n")
        for n in c_syms:
            f.write(f'  printf("%s\\t%s\\n", "{n}", &{n} && {n} ? CFStringGetCStringPtr({n}, kCFStringEncodingUTF8) ?: [(__bridge NSString*){n} UTF8String] : "(null)");\n')
        for n in objc_syms:
            f.write(f'  printf("%s\\t%s\\n", "{n}", &{n} && {n} ? [(NSString*){n} UTF8String] : "(null)");\n')
        f.write("  return 0;\n}\n")
    fw_flags = sum((["-framework", fw] for fw in FRAMEWORKS), [])
    subprocess.run(["clang", "-fobjc-arc", "-Wno-everything", "-isysroot", SDK, probe, "-o",
                    os.path.join(tmp, "probe")] + fw_flags, check=True)
    values = dict(l.split("\t", 1) for l in subprocess.run(
        [os.path.join(tmp, "probe")], capture_output=True, text=True, check=True).stdout.splitlines())

    def lit(v):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'

    hdr = ("// Generated by scripts/gen-compat-constants.py. Do not edit.\n"
           "// String constants newer than OS X 10.10, defined with the values this\n"
           "// build host's frameworks export (see the script for why).\n")
    with open(os.path.join(OUT_DIR, "compat_constants.c"), "w") as f:
        f.write(hdr + "#include <CoreFoundation/CoreFoundation.h>\n\n")
        for n in c_syms:
            if values.get(n, "(null)") != "(null)":
                f.write(f'__attribute__((visibility("default"), used)) const CFStringRef {n} = CFSTR({lit(values[n])});\n')
    with open(os.path.join(OUT_DIR, "compat_constants_objc.m"), "w") as f:
        f.write(hdr + "#import <Foundation/Foundation.h>\n\n")
        for n in objc_syms:
            if values.get(n, "(null)") != "(null)":
                f.write(f'__attribute__((visibility("default"), used)) NSString* const {n} = @{lit(values[n])};\n')
    print(f"C constants: {len(c_syms)}, ObjC constants: {len(objc_syms)}, not string constants: {len(skipped)}")
    for n in c_syms + objc_syms:
        print(f"  {n} = {values.get(n)}")
    if skipped:
        print("skipped (need call-site guards):", " ".join(skipped))


if __name__ == "__main__":
    main()
