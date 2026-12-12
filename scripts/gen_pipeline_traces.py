#!/usr/bin/env python3
# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
"""Run the pipeline demo programs on the RTL and record what the pipeline did.

For every docs/figures/pipeline/<name>.S this writes, next to it:

    <name>.dis    the disassembly
    <name>.pipe   one line per clock: which instruction was in which pipeline
                  register (the +pipe trace of verif/ACT4/tb/tb_meds_s1_act.sv)

Both are committed, so drawing the charts (scripts/gen_pipeline_charts.py) needs
only Python.  Run this again after any RTL change that alters pipeline timing:

    make pipeline-traces          # needs riscv64-unknown-elf-gcc and verilator
"""
from __future__ import annotations

import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEMOS = ROOT / "docs" / "figures" / "pipeline"
WORK = ROOT / "build" / "pipeline"
CC = "riscv64-unknown-elf-gcc"
OBJDUMP = "riscv64-unknown-elf-objdump"

sys.path.insert(0, str(ROOT / "scripts"))
import elf2hex   # noqa: E402
import run_act4  # noqa: E402


def sh(cmd: list[str]) -> str:
    r = subprocess.run(cmd, capture_output=True, text=True, cwd=ROOT)
    if r.returncode != 0:
        sys.exit(f"error: {' '.join(cmd)}\n{r.stdout}{r.stderr}")
    return r.stdout


def main() -> int:
    for tool in (CC, OBJDUMP, "verilator"):
        if not shutil.which(tool):
            sys.exit(f"error: {tool} not found; the committed .pipe files are still usable")
    exe = run_act4.build(jobs=4)
    if exe is None:
        return 2
    WORK.mkdir(parents=True, exist_ok=True)

    for src in sorted(DEMOS.glob("*.S")):
        name = src.stem
        elf = WORK / f"{name}.elf"
        hexf = WORK / f"{name}.hex"
        sh([CC, "-march=rv64ia_zicsr_zifencei", "-mabi=lp64", "-nostdlib", "-nostartfiles",
            "-static", f"-I{DEMOS}", "-T", str(DEMOS / "demo.ld"), "-o", str(elf), str(src)])
        # Only the code: the data section is noise in a pipeline chart.
        dis = sh([OBJDUMP, "-d", "--no-show-raw-insn", "-j", ".text", str(elf)])
        (DEMOS / f"{name}.dis").write_text(
            "\n".join(ln.rstrip() for ln in dis.splitlines() if ":" in ln and "file format" not in ln) + "\n")
        img = elf2hex.Elf(str(elf))
        hexf.write_text(elf2hex.to_hex(img, run_act4.RAM_BASE, run_act4.RAM_SIZE))
        pipe = DEMOS / f"{name}.pipe"
        r = subprocess.run([str(exe), f"+hex={hexf}", f"+tohost={img.symbols()['tohost']:x}",
                            "+max_cycles=5000", f"+pipe={pipe}"],
                           capture_output=True, text=True, cwd=ROOT)
        if r.returncode != 0 or "=== PASS" not in r.stdout:
            sys.exit(f"error: demo {name} did not finish\n{r.stdout[-800:]}")
        cycles = sum(1 for _ in pipe.open())
        print(f"  {name:<12} {cycles:>4} cycles  -> {pipe.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
