#!/usr/bin/env python3
"""Regenerate a patch series from a patched checkout.

Usage: export-patches.py <series-dir> <src-dir> <base-ref> [--check]

Each file changed in <src-dir> relative to <base-ref> (e.g. the tag
152.0.7977.149), including new untracked files, goes to the topic patch that
already lists it in <series-dir>. Files no patch claims are reported and go
to 0099-unsorted.patch, so nothing is silently lost. overlay/ files and build
output are excluded.

--check only reports what would change.
"""
import os, re, subprocess, sys

EXCLUDE = re.compile(r"^(out/|oldbrowser/|third_party/(?!blink/|mozilla/|apple_apsl/))")


def git(src, *args, check=True):
    return subprocess.run(["git", "-C", src, *args], capture_output=True, text=True,
                          check=check).stdout


def main():
    series_dir, src, base = sys.argv[1:4]
    check = "--check" in sys.argv
    series = [l.strip() for l in open(os.path.join(series_dir, "series")) if l.strip()]
    owner = {}
    for name in series:
        for line in open(os.path.join(series_dir, name), errors="replace"):
            m = re.match(r"diff --git a/(\S+) b/(\S+)", line)
            if m:
                owner[m.group(2)] = name
    changed = set(git(src, "diff", "--name-only", base).split())
    untracked = set(git(src, "ls-files", "--others", "--exclude-standard").split())
    # Entries ending in "/" are stale nested dependency checkouts, not sources.
    files = sorted(f for f in changed | untracked
                   if not EXCLUDE.match(f) and not f.endswith("/"))
    topics = []
    topics_file = os.path.join(series_dir, "topics")
    if os.path.exists(topics_file):
        for line in open(topics_file):
            line = line.split("#", 1)[0].split()
            if len(line) == 2:
                topics.append((line[0], line[1]))
        topics.sort(key=lambda t: -len(t[0]))  # longest prefix wins
    by_patch, unsorted = {}, []
    for f in files:
        name = owner.get(f) or next((p for pre, p in topics if f.startswith(pre)), None)
        (by_patch.setdefault(name, []) if name else unsorted).append(f)
    if unsorted:
        by_patch.setdefault("0099-unsorted.patch", []).extend(unsorted)
        print("unclaimed files -> 0099-unsorted.patch:\n  " + "\n  ".join(unsorted))
    new_files = [f for f in files if f in untracked]
    if new_files and not check:
        git(src, "add", "--intent-to-add", "--", *new_files)
    try:
        for name, fs in sorted(by_patch.items()):
            print(f"{name:40} {len(fs):3} files")
            if not check:
                diff = git(src, "diff", "--binary", "--full-index", base, "--", *fs)
                with open(os.path.join(series_dir, name), "w") as out:
                    out.write(diff)
        dropped = [n for n in series if n not in by_patch]
        for n in dropped:
            print(f"{n:40} (no changes left; removed)")
            if not check:
                os.remove(os.path.join(series_dir, n))
        if not check:
            with open(os.path.join(series_dir, "series"), "w") as out:
                out.write("\n".join(sorted(by_patch)) + "\n")
    finally:
        if new_files and not check:
            git(src, "reset", "-q", "--", *new_files)


if __name__ == "__main__":
    main()
