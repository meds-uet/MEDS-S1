#!/usr/bin/env python3
# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
"""Run ACT4 architectural certification tests on the MEDS-S1 core.

The ACT4 framework (riscv-arch-test) produces self-checking ELFs: each one
already contains the results the Sail reference model computed, and compares
its own results against them.  All that is left to do is run every ELF on the
RTL and see whether it reports a pass.  This script does that:

  1. builds the harness verif/ACT4/tb/tb_meds_s1_act.sv once, with Verilator
  2. turns each ELF into a memory image (scripts/elf2hex.py)
  3. runs it, and reads the verdict

A test passes when the simulation exits 0 AND prints "=== PASS".  Requiring
both is the same rule the unit-test runner uses: a run that dies quietly must
not count.

Usage:
    python3 scripts/run_act4.py                      # every ELF under build/act4/elfs
    python3 scripts/run_act4.py --filter I-add       # tests whose path contains this
    python3 scripts/run_act4.py --stall              # with random memory back-pressure
    python3 scripts/run_act4.py --filter I-add-00 --trace   # write an instruction trace

Known failures are listed in verif/ACT4/known_failures.txt, one per line with
the reason.  A listed test that fails does not fail the run; a listed test
that PASSES does, so the list cannot go stale.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import pathlib
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
RTL = ROOT / "rtl"
TB = ROOT / "verif" / "ACT4" / "tb" / "tb_meds_s1_act.sv"
WAIVERS = ROOT / "verif" / "verilator.vlt"
KNOWN = ROOT / "verif" / "ACT4" / "known_failures.txt"
BUILD = ROOT / "build" / "act4"
TOP = "tb_meds_s1_act"

sys.path.insert(0, str(ROOT / "scripts"))
import elf2hex  # noqa: E402

# Must match the harness and verif/ACT4/config/*/link.ld.
RAM_BASE = 0x8000_0000
RAM_SIZE = 0x0080_0000


def rtl_sources() -> list[pathlib.Path]:
    """All RTL, packages first."""
    files = sorted(RTL.rglob("*.sv"))
    pkgs = [f for f in files if f.name.endswith("_pkg.sv")]
    return pkgs + [f for f in files if not f.name.endswith("_pkg.sv")]


def build(jobs: int) -> pathlib.Path | None:
    """Verilate and compile the harness.  Returns the executable, or None."""
    objdir = BUILD / "obj"
    objdir.mkdir(parents=True, exist_ok=True)
    srcs = rtl_sources()
    cmd = [
        "verilator", "--binary", "--timing", "-Wall", "-O2",
        "--top-module", TOP, "--Mdir", str(objdir), "-o", TOP, "-j", str(jobs),
        *[f"-I{d}" for d in sorted({str(p.parent) for p in srcs})],
        str(WAIVERS), *[str(p) for p in srcs], str(TB),
    ]
    t0 = time.time()
    r = subprocess.run(cmd, capture_output=True, text=True, cwd=ROOT)
    if r.returncode != 0:
        print(r.stdout[-3000:] + r.stderr[-6000:])
        print("error: the ACT4 harness did not build")
        return None
    print(f"built the harness in {time.time() - t0:.0f}s")
    return objdir / TOP


def load_known() -> dict[str, str]:
    """name -> reason.  Lines are `<test name>  # reason`; blank and # lines are skipped."""
    known: dict[str, str] = {}
    if not KNOWN.exists():
        return known
    for line in KNOWN.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, _, reason = line.partition("#")
        known[name.strip()] = reason.strip()
    return known


def run_one(exe: pathlib.Path, elf: pathlib.Path, elf_root: pathlib.Path, args) -> dict:
    rel = elf.relative_to(elf_root)
    name = rel.stem                                   # I-add-00
    suite = rel.parent.name                           # I
    work = BUILD / "run" / rel.parent
    work.mkdir(parents=True, exist_ok=True)
    hexfile = work / f"{name}.hex"
    log = work / f"{name}.log"
    t0 = time.time()
    try:
        img = elf2hex.Elf(str(elf))
        hexfile.write_text(elf2hex.to_hex(img, RAM_BASE, RAM_SIZE))
        tohost = img.symbols()["tohost"]
    except (ValueError, KeyError, OSError) as e:
        return dict(name=name, suite=suite, ok=False, why=f"could not load ELF: {e}",
                    cycles=0, retired=0, secs=0.0, log=str(log))

    cmd = [str(exe), f"+hex={hexfile}", f"+tohost={tohost:x}", f"+max_cycles={args.max_cycles}"]
    if args.stall:
        cmd += ["+stall", f"+verilator+seed+{args.seed}"]
    if args.trace:
        cmd.append(f"+trace={work / (name + '.trace')}")
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, errors="replace",
                           cwd=ROOT, timeout=args.timeout)
        out, rc = r.stdout + r.stderr, r.returncode
    except subprocess.TimeoutExpired as e:
        out = (e.stdout or b"").decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
        out += f"\n=== FAIL : wall-clock timeout after {args.timeout}s ===\n"
        rc = -1
    log.write_text(out)

    ok = rc == 0 and "=== PASS" in out
    why = ""
    if not ok:
        fails = [ln for ln in out.splitlines() if "=== FAIL" in ln or "RVCP" in ln or "%Error" in ln]
        why = fails[-1].strip() if fails else f"exit code {rc}"
    cycles = retired = 0
    for ln in out.splitlines():
        if ln.startswith("tb_meds_s1_act:") and "cycles" in ln:
            parts = ln.split()
            cycles, retired = int(parts[1]), int(parts[3])
    if not args.keep and ok:
        hexfile.unlink(missing_ok=True)
    return dict(name=name, suite=suite, ok=ok, why=why, cycles=cycles, retired=retired,
                secs=time.time() - t0, log=str(log.relative_to(ROOT)))


def write_report(results: list[dict], known: dict[str, str], args, elapsed: float) -> None:
    suites: dict[str, list[dict]] = {}
    for r in results:
        suites.setdefault(r["suite"], []).append(r)
    passed = sum(r["ok"] for r in results)
    lines = [
        "# ACT4 results: MEDS-S1",
        "",
        f"**{passed} of {len(results)} tests pass**"
        + (" (with random memory back-pressure)" if args.stall else "") + ".",
        "",
        "| Suite | Tests | Pass | Fail |",
        "|---|---:|---:|---:|",
    ]
    for s in sorted(suites):
        n = len(suites[s])
        p = sum(r["ok"] for r in suites[s])
        lines.append(f"| {s} | {n} | {p} | {n - p} |")
    lines.append(f"| **total** | **{len(results)}** | **{passed}** | **{len(results) - passed}** |")
    failed = [r for r in results if not r["ok"]]
    if failed:
        lines += ["", "## Failing tests", "", "| Test | Suite | Known? | What it reported |", "|---|---|---|---|"]
        for r in sorted(failed, key=lambda r: (r["suite"], r["name"])):
            k = known.get(r["name"])
            lines.append(f"| `{r['name']}` | {r['suite']} | {'yes: ' + k if k else 'no'} | {r['why']} |")
    cyc = sum(r["cycles"] for r in results)
    ret = sum(r["retired"] for r in results)
    if ret:
        lines += ["", f"{cyc:,} cycles for {ret:,} retired instructions "
                      f"({cyc / ret:.2f} cycles per instruction), {elapsed:.0f}s wall clock."]
    (BUILD / "report.md").write_text("\n".join(lines) + "\n")
    (BUILD / "results.json").write_text(json.dumps(results, indent=1) + "\n")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--elfs", default=str(BUILD / "elfs"),
                    help="directory of test ELFs, searched recursively (default build/act4/elfs)")
    ap.add_argument("--filter", help="run only tests whose path contains this")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    ap.add_argument("--stall", action="store_true", help="random memory back-pressure")
    ap.add_argument("--seed", type=int, default=1, help="seed for --stall")
    ap.add_argument("--max-cycles", type=int, default=2_000_000)
    ap.add_argument("--timeout", type=int, default=900, help="wall-clock seconds per test")
    ap.add_argument("--trace", action="store_true", help="write build/act4/run/**/<test>.trace")
    ap.add_argument("--keep", action="store_true", help="keep the .hex image of passing tests")
    ap.add_argument("--no-build", action="store_true", help="reuse build/act4/obj")
    args = ap.parse_args()

    if not shutil.which("verilator"):
        print("error: verilator not found; see docs/guidelines/ONBOARDING.md")
        return 2
    elf_root = pathlib.Path(args.elfs).resolve()
    elfs = sorted(p for p in elf_root.rglob("*.elf") if not p.name.endswith(".sig.elf"))
    if args.filter:
        elfs = [e for e in elfs if args.filter in str(e.relative_to(elf_root))]
    if not elfs:
        print(f"no test ELFs under {elf_root}; run `make act4-elfs` first")
        return 1

    exe = BUILD / "obj" / TOP
    if not (args.no_build and exe.exists()):
        built = build(args.jobs)
        if built is None:
            return 2
        exe = built

    known = load_known()
    print(f"ACT4: {len(elfs)} test(s), {args.jobs} job(s)"
          + (", random memory back-pressure" if args.stall else "") + "\n")
    t0 = time.time()
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as ex:
        futs = [ex.submit(run_one, exe, e, elf_root, args) for e in elfs]
        for f in concurrent.futures.as_completed(futs):
            r = f.result()
            results.append(r)
            mark = "PASS" if r["ok"] else ("KNOWN" if r["name"] in known else "FAIL")
            if not r["ok"] or len(elfs) <= 40:
                print(f'  [{mark:<5}] {r["suite"]:<14} {r["name"]:<40} {r["why"][:90]}')
    elapsed = time.time() - t0
    write_report(results, known, args, elapsed)

    passed = [r for r in results if r["ok"]]
    failed = [r for r in results if not r["ok"]]
    new_fail = [r for r in failed if r["name"] not in known]
    stale = [r for r in passed if r["name"] in known]

    print()
    suites: dict[str, list[dict]] = {}
    for r in results:
        suites.setdefault(r["suite"], []).append(r)
    for s in sorted(suites):
        n, p = len(suites[s]), sum(r["ok"] for r in suites[s])
        print(f"  {s:<14} {p:>3} / {n:<3}" + ("" if p == n else "   <-- failing"))
    print(f"\n{len(passed)}/{len(results)} passed in {elapsed:.0f}s   "
          f"(report: build/act4/report.md, logs: build/act4/run/)")
    if stale:
        print("\nThese are listed in verif/ACT4/known_failures.txt but PASS -- remove them:")
        for r in sorted(stale, key=lambda r: r["name"]):
            print(f"  {r['name']}")
    if failed and not new_fail:
        print(f"\nAll {len(failed)} failure(s) are listed in verif/ACT4/known_failures.txt.")
    return 1 if (new_fail or stale) else 0


if __name__ == "__main__":
    sys.exit(main())
