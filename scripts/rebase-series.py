#!/usr/bin/env python3
"""Rebase a patch series onto a new base, file by file, with git apply --3way.

Usage: rebase-series.py <series-dir> <worktree> <report.tsv>
The worktree must be at the new base with the old base's blobs present in its object store.
Each patch's result is committed ("<patch>") so conflicts can be resolved and the series regenerated.
Report columns: patch, file, status (clean|3way|conflict|missing|failed), detail.
"""
import os, re, subprocess, sys

series_dir, wt, report_path = sys.argv[1:4]

def git(*a, input=None):
    return subprocess.run(["git", "-C", wt, *a], input=input, capture_output=True)

def split(patch_bytes):
    parts = re.split(rb'(?m)^(?=diff --git )', patch_bytes)
    for p in parts:
        if p.startswith(b"diff --git "):
            m = re.match(rb'diff --git a/(\S+) b/(\S+)', p)
            yield m.group(2).decode(), p

rows = []
for name in open(os.path.join(series_dir, "series")).read().split():
    for path, chunk in split(open(os.path.join(series_dir, name), "rb").read()):
        new_file = b"\nnew file mode" in chunk.split(b"@@", 1)[0]
        if not new_file and not os.path.exists(os.path.join(wt, path)):
            rows.append((name, path, "missing", "file gone at new base")); continue
        r = git("apply", "--check", "-", input=chunk)
        if r.returncode == 0:
            git("apply", "--index", "-", input=chunk); rows.append((name, path, "clean", "")); continue
        r = git("apply", "--3way", "-", input=chunk)
        err = r.stderr.decode(errors="replace").strip().splitlines()
        unmerged = git("diff", "--name-only", "--diff-filter=U", "--", path).stdout.strip()
        if unmerged:
            rows.append((name, path, "conflict", ""))
        elif r.returncode == 0:
            rows.append((name, path, "3way", ""))
        else:
            rows.append((name, path, "failed", err[-1] if err else ""))
    git("add", "-A")
    git("-c", "user.name=OldBrowser", "-c", "user.email=build@local", "commit", "-q", "--allow-empty", "-m", name)
    print(name, {s: sum(1 for r in rows if r[0] == name and r[2] == s) for s in ("clean", "3way", "conflict", "missing", "failed")}, flush=True)

with open(report_path, "w") as f:
    f.write("patch\tfile\tstatus\tdetail\n")
    for r in rows: f.write("\t".join(r) + "\n")
