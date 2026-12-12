#!/usr/bin/env python3
"""Publish an OldBrowser update: write and sign updates/appcast.json.

Usage:
  publish-update.py --generate-key            # once; writes the private key
  publish-update.py --show-public-key         # hex for oldbrowser_update_public_key
  publish-update.py <OldBrowser-<ver>-<date>.dmg> --url <https://.../the.dmg>
                    [--build N] [--notes "..."] [--min-os 10.10]
                    [--out updates/appcast.json]
  publish-update.py --verify updates/appcast.json

The browser (oldbrowser/updater) fetches the manifest at the URL baked into
the build (oldbrowser_update_url), checks the Ed25519 signature over the exact
payload string with the baked-in public key, and if version.build is newer than
the running build, downloads the .dmg, checks its SHA-256 and stages it.

Publishing is: build, scripts/package.sh, upload the .dmg somewhere static
(a GitHub release works), run this script with that URL, commit and push the
manifest so it is served at oldbrowser_update_url.

The private key lives outside the repo (default
~/chromium-build/oldbrowser-update-key.hex). Back it up: a lost key means
shipping a new build by hand with a new key.

Ed25519 is implemented here (RFC 8032 reference algorithm, with the RFC's
test vector as a self-test) because the system LibreSSL can't do it.
"""
import argparse, hashlib, json, os, re, secrets, sys

# RFC 8032 Ed25519 reference implementation (pure Python), with the RFC test vector.
import hashlib
p = 2**255 - 19
d = -121665 * pow(121666, p - 2, p) % p
q = 2**252 + 27742317777372353535851937790883648493
def H(m): return hashlib.sha512(m).digest()
def inv(x): return pow(x, p - 2, p)
def pt_add(P, Q):
    X1, Y1, Z1, T1 = P; X2, Y2, Z2, T2 = Q
    A = (Y1 - X1) * (Y2 - X2) % p; B = (Y1 + X1) * (Y2 + X2) % p
    C = 2 * T1 * T2 * d % p; D = 2 * Z1 * Z2 % p
    E, F, G, Hh = B - A, D - C, D + C, B + A
    return (E * F % p, G * Hh % p, F * G % p, E * Hh % p)
def pt_mul(s, P):
    Q = (0, 1, 1, 0)
    while s > 0:
        if s & 1: Q = pt_add(Q, P)
        P = pt_add(P, P); s >>= 1
    return Q
def pt_eq(P, Q):
    X1, Y1, Z1, _ = P; X2, Y2, Z2, _ = Q
    return (X1 * Z2 - X2 * Z1) % p == 0 and (Y1 * Z2 - Y2 * Z1) % p == 0
modp_sqrt_m1 = pow(2, (p - 1) // 4, p)
def recover_x(y, sign):
    if y >= p: return None
    x2 = (y * y - 1) * inv(d * y * y + 1)
    if x2 == 0: return None if sign else 0
    x = pow(x2, (p + 3) // 8, p)
    if (x * x - x2) % p != 0: x = x * modp_sqrt_m1 % p
    if (x * x - x2) % p != 0: return None
    if (x & 1) != sign: x = p - x
    return x
g_y = 4 * inv(5) % p
g_x = recover_x(g_y, 0)
G = (g_x, g_y, 1, g_x * g_y % p)
def pt_compress(P):
    zinv = inv(P[2]); x = P[0] * zinv % p; y = P[1] * zinv % p
    return int.to_bytes(y | ((x & 1) << 255), 32, "little")
def pt_decompress(s):
    if len(s) != 32: return None
    y = int.from_bytes(s, "little"); sign = y >> 255; y &= (1 << 255) - 1
    x = recover_x(y, sign)
    return None if x is None else (x, y, 1, x * y % p)
def secret_expand(secret):
    h = H(secret); a = int.from_bytes(h[:32], "little")
    a &= (1 << 254) - 8; a |= (1 << 254)
    return a, h[32:]
def secret_to_public(secret):
    a, _ = secret_expand(secret); return pt_compress(pt_mul(a, G))
def sign(secret, msg):
    a, prefix = secret_expand(secret); A = pt_compress(pt_mul(a, G))
    r = int.from_bytes(H(prefix + msg), "little") % q
    Rs = pt_compress(pt_mul(r, G))
    h = int.from_bytes(H(Rs + A + msg), "little") % q
    s = (r + h * a) % q
    return Rs + int.to_bytes(s, 32, "little")
def verify(public, msg, signature):
    if len(public) != 32 or len(signature) != 64: return False
    A = pt_decompress(public)
    if not A: return False
    Rs = signature[:32]; R = pt_decompress(Rs)
    if not R: return False
    s = int.from_bytes(signature[32:], "little")
    if s >= q: return False
    h = int.from_bytes(H(Rs + public + msg), "little") % q
    return pt_eq(pt_mul(s, G), pt_add(R, pt_mul(h, A)))


def self_test():
    sk = bytes.fromhex("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb")
    pk = bytes.fromhex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")
    sig = bytes.fromhex("92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da"
                        "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")
    assert secret_to_public(sk) == pk and sign(sk, b"\x72") == sig and verify(pk, b"\x72", sig)


DEFAULT_KEY = os.path.expanduser("~/chromium-build/oldbrowser-update-key.hex")
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load_key(path):
    try:
        key = bytes.fromhex(open(path).read().strip())
    except OSError:
        sys.exit(f"no private key at {path}; run with --generate-key first")
    if len(key) != 32:
        sys.exit(f"{path} is not a 32-byte hex seed")
    return key


def main():
    self_test()
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dmg", nargs="?")
    ap.add_argument("--url", help="where the .dmg will be downloaded from (https)")
    ap.add_argument("--build", type=int, default=1, help="OldBrowser build number within this Chromium version (oldbrowser_build_number)")
    ap.add_argument("--notes", default="")
    ap.add_argument("--min-os", default="10.10")
    ap.add_argument("--out", default=os.path.join(REPO, "updates", "appcast.json"))
    ap.add_argument("--key", default=DEFAULT_KEY)
    ap.add_argument("--generate-key", action="store_true")
    ap.add_argument("--show-public-key", action="store_true")
    ap.add_argument("--verify", metavar="MANIFEST")
    a = ap.parse_args()

    if a.generate_key:
        if os.path.exists(a.key):
            sys.exit(f"{a.key} exists; not overwriting")
        os.makedirs(os.path.dirname(a.key), exist_ok=True)
        seed = secrets.token_bytes(32)
        with open(os.open(a.key, os.O_WRONLY | os.O_CREAT, 0o600), "w") as f:
            f.write(seed.hex() + "\n")
        print(f"private key: {a.key}")
        print(f"public key (oldbrowser_update_public_key): {secret_to_public(seed).hex()}")
        return 0
    if a.show_public_key:
        print(secret_to_public(load_key(a.key)).hex())
        return 0
    if a.verify:
        m = json.load(open(a.verify))
        pub = secret_to_public(load_key(a.key))
        ok = verify(pub, m["payload"].encode(), bytes.fromhex(m["signature"]))
        print("signature OK" if ok else "signature INVALID", json.loads(m["payload"]))
        return 0 if ok else 1

    if not a.dmg or not a.url:
        ap.error("need a .dmg and --url (or --generate-key / --show-public-key / --verify)")
    if not a.url.startswith("https://"):
        ap.error("--url must be https")
    m = re.search(r"(\d+\.\d+\.\d+\.\d+)", os.path.basename(a.dmg))
    if not m:
        ap.error("can't find the Chromium version in the .dmg name")
    version = m.group(1)
    sha = hashlib.sha256()
    with open(a.dmg, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            sha.update(chunk)
    payload = json.dumps({"version": version, "build": a.build, "url": a.url,
                          "sha256": sha.hexdigest(), "min_os": a.min_os,
                          "notes": a.notes, "size": os.path.getsize(a.dmg)},
                         separators=(",", ":"), sort_keys=True)
    key = load_key(a.key)
    signature = sign(key, payload.encode())
    assert verify(secret_to_public(key), payload.encode(), signature)
    os.makedirs(os.path.dirname(a.out), exist_ok=True)
    with open(a.out, "w") as f:
        json.dump({"payload": payload, "signature": signature.hex()}, f, indent=1)
        f.write("\n")
    print(f"wrote {a.out}: OldBrowser {version} build {a.build}, {a.url}")
    print("Now commit and push it so it is served at the build's oldbrowser_update_url.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
