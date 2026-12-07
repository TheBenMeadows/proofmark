#!/usr/bin/env python3
"""Mutation check for proofmark's own tests.

For each mutant, copies the package to a scratch directory, applies one deliberate bug, and runs
`gno test`. A mutant the tests still pass on is a hole in the suite. Exit status 1 when any survives.

Usage: mutate.py <package dir>   (GNOROOT and PATH must already point at a gno toolchain)
"""
import os
import shutil
import subprocess
import sys
import tempfile

MUTANTS = [
    ("int shrink ignores the origin", "gen.gno",
     "\tout := []any{o}\n\t// x and o lie", "\tout := []any{g.lo}\n\t// x and o lie"),
    ("int shrink stops after the origin", "gen.gno",
     "\tfor d := (x - o) / 2; d != 0; d /= 2 {", "\tfor d := (x - o) / 2; false; d /= 2 {"),
    ("slice shrink never simplifies elements", "gen.gno",
     "\t\tfor _, c := range g.elem.Shrink(xs[i]) {", "\t\tfor _, c := range g.elem.Shrink(xs[i])[:0] {"),
    ("string shrink never drops a character", "gen.gno",
     "\t\tout = append(out, string(cut))", "\t\t_ = cut"),
    ("a panicking property is not a failure", "check.gno",
     "\t\tif r := recover(); r != nil {", "\t\tif r := recover(); r != nil && false {"),
    ("shrinker keeps a candidate that passes", "check.gno",
     "\t\t\t\tif err := runProperty(prop, trial); err != nil {", "\t\t\t\tif err := runProperty(prop, trial); err == nil {\n\t\t\t\t\terr = first"),
    ("replay runs steps whose precondition fails", "machine.gno",
     "\t\tif !r.allowed(s) {\n\t\t\tcontinue\n\t\t}\n\t\tran = append(ran, s)", "\t\tran = append(ran, s)"),
    ("generation ignores preconditions", "machine.gno",
     "\t\tif r.allowed(s) {\n\t\t\treturn s, true\n\t\t}", "\t\treturn s, true"),
    ("sequence shrinker never removes steps", "machine.gno",
     "\t\tfor chunk := len(best) / 2; chunk >= 1 && !improved; chunk /= 2 {", "\t\tfor chunk := 0; chunk >= 1 && !improved; chunk /= 2 {"),
    ("sequence shrinker never simplifies arguments", "machine.gno",
     "\t\t\t\tfor _, c := range gens[ai].Shrink(best[si].Args[ai]) {", "\t\t\t\tfor _, c := range gens[ai].Shrink(best[si].Args[ai])[:0] {"),
    ("values used in several places are never simplified together", "machine.gno",
     "\t\t\t\t\tif replaced < 2 {", "\t\t\t\t\tif true {"),
    ("the invariant is never checked", "machine.gno",
     "\tif r.m.Invariant != nil {", "\tif false && r.m.Invariant != nil {"),
    ("the random source ignores its seed", "rand.gno",
     "\treturn &Rand{state: seed}", "\treturn &Rand{state: 7}"),
]


def run_tests(pkg: str) -> bool:
    res = subprocess.run(["gno", "test", "."], cwd=pkg, capture_output=True, text=True, timeout=600)
    return res.returncode == 0


def main() -> int:
    src = os.path.abspath(sys.argv[1])
    survivors = 0
    for name, fname, old, new in MUTANTS:
        if fname.endswith(":skip"):
            continue
        scratch = tempfile.mkdtemp(prefix="pm-mut-")
        pkg = os.path.join(scratch, "proofmark")
        shutil.copytree(src, pkg)
        path = os.path.join(pkg, fname)
        text = open(path).read()
        if text.count(old) != 1:
            print(f"SETUP  {name}: pattern found {text.count(old)} times in {fname}")
            survivors += 1
            shutil.rmtree(scratch)
            continue
        open(path, "w").write(text.replace(old, new))
        passed = run_tests(pkg)
        print(f"{'SURVIVED' if passed else 'killed  '}  {name}")
        survivors += passed
        shutil.rmtree(scratch)
    print(f"{survivors} surviving or broken mutants out of {sum(1 for m in MUTANTS if not m[1].endswith(':skip'))}")
    return 1 if survivors else 0


if __name__ == "__main__":
    sys.exit(main())
