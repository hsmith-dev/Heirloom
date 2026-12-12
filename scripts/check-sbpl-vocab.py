#!/usr/bin/env python3
"""Flag sandbox-profile (SBPL) identifiers not proven to work on OS X 10.10/10.11.

Usage: check-sbpl-vocab.py <known-good-dir> <common.sb> <profile.sb>...

Chromium compiles each process's sandbox from common.sb followed by its own
profile. 10.10's sandbox compiler rejects the whole profile on any operation or
filter it doesn't know, and then the process can't start.

<known-good-dir> holds profiles known to load on 10.10 (Chromium Legacy's
127-era sandbox/policy/mac/*.sb). Both sets are parsed as s-expressions and
evaluated only along the branches taken on 10.10 and 10.11: `(if (>= os-version
N) ...)`, `(when ...)`, `and/or/not`, and `(defined? 'x)`. A word counts as
proven if the known-good profiles use it on a branch reachable on that OS
version. Our profiles are checked the same way, so a new identifier behind a
correct guard doesn't show up.

`(defined? 'x)` is taken as true only if x is already proven. That's the
conservative reading of legacy's `(if (not (defined? 'vnode-type)) old new)`
pattern.
"""
import glob, os, re, sys

TOKEN_RE = re.compile(r'#?"(?:\\.|[^"\\])*"|;[^\n]*|[()]|\'|[^\s()\']+')


class Sym(str):
    pass


def parse(text):
    stack, line = [[]], 1
    for m in TOKEN_RE.finditer(text):
        t = m.group()
        line += text.count("\n", 0, m.start()) - (line - 1) if False else 0
        if t.startswith(";"):
            continue
        if t == "(":
            stack.append([])
        elif t == ")":
            done = stack.pop()
            stack[-1].append(done)
        elif t == "'":
            stack[-1].append(Sym("quote"))
        elif t.startswith('"') or t.startswith('#"'):
            stack[-1].append(("str", t))
        else:
            try:
                stack[-1].append(int(t))
            except ValueError:
                stack[-1].append(Sym(t))
    return stack[0]


UNKNOWN = object()


def cond(expr, env):
    """Evaluate a guard to True/False/UNKNOWN."""
    if isinstance(expr, int):
        return expr
    if isinstance(expr, Sym):
        if expr == "os-version":
            return env["os"]
        if expr in ("#t",):
            return True
        if expr in ("#f",):
            return False
        return UNKNOWN
    if not isinstance(expr, list) or not expr:
        return UNKNOWN
    op, args = expr[0], expr[1:]
    if op in (">=", "<=", "<", ">", "="):
        a, b = cond(args[0], env), cond(args[1], env)
        if UNKNOWN in (a, b):
            return UNKNOWN
        return {">=": a >= b, "<=": a <= b, "<": a < b, ">": a > b, "=": a == b}[op]
    if op == "not":
        v = cond(args[0], env)
        return UNKNOWN if v is UNKNOWN else (not v)
    if op in ("and", "or"):
        vals = [cond(a, env) for a in args]
        if op == "and":
            if False in vals:
                return False
            return UNKNOWN if UNKNOWN in vals else True
        if True in vals:
            return True
        return UNKNOWN if UNKNOWN in vals else False
    if op == "defined?":
        name = args[-1]
        return name in env["proven"] or name in env["defined"]
    return UNKNOWN  # param-true? etc.: runtime parameters, explore both branches


def walk(forms, env, visit):
    for f in forms:
        if not isinstance(f, list) or not f:
            continue
        head = f[0]
        if head in ("if", "when") and len(f) >= 3:
            c = cond(f[1], env)
            walk([f[1]], env, visit)
            then, els = f[2:3], (f[3:] if head == "if" else [])
            if head == "when":
                then = f[2:]
            if c is not False:
                walk(then, env, visit)
            if c is not True:
                walk(els, env, visit)
            continue
        if head == "define":
            target = f[1]
            name = target[0] if isinstance(target, list) and target else target
            if isinstance(name, Sym):
                env["defined"].add(name)
        if isinstance(head, Sym):
            visit(head, f)
        walk(f[1:], env, visit)


# TinyScheme builtins: always available, not sandbox vocabulary.
BUILTINS = {"and", "or", "not", "let", "let*", "begin", "if", "when", "define", "lambda",
            "string-append", "string=?", "string-length", "substring", "equal?", "string?",
            "string->number", "list", "cons", "car", "cdr", "+", "-", ">=", "<=", "<", ">", "=",
            "quote", "defined?"}


def proven_words(paths, os_version):
    env = {"os": os_version, "proven": set(), "defined": set()}
    words = set(BUILTINS)
    for p in paths:
        walk(parse(open(p).read()), env, lambda w, f: words.add(w))
    return words | env["defined"]


def main():
    good_dir, common, profiles = sys.argv[1], sys.argv[2], sys.argv[3:]
    good_paths = sorted(glob.glob(os.path.join(good_dir, "*.sb")))
    total = 0
    for osv in (1010, 1011):
        proven = proven_words(good_paths, osv)
        for p in profiles:
            env = {"os": osv, "proven": proven, "defined": set()}
            hits = {}
            forms = parse(open(common).read()) + parse(open(p).read())
            walk(forms, env, lambda w, f: hits.setdefault(w, f) if w not in proven
                 and w not in env["defined"] else None)
            for w, f in sorted(hits.items()):
                snippet = re.sub(r"\s+", " ", str(f))[:90]
                print(f"[{osv}] {os.path.basename(p)}: '{w}' reachable but unproven on 10.10: {snippet}")
            total += len(hits)
    print(f"{total} reachable unproven identifiers")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
