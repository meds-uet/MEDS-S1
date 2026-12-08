#!/usr/bin/env python3
# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
"""
Draw the pipeline charts of the S1 core documentation (docs/figures/core-2x-*.svg).

A pipeline chart shows which instruction is in which stage on every clock.
These are NOT drawn by hand: each one is rendered from a trace the simulator
wrote while the RTL ran a small program,

    docs/figures/pipeline/<name>.S      the program
    docs/figures/pipeline/<name>.dis    its disassembly        (make pipeline-traces)
    docs/figures/pipeline/<name>.pipe   what the pipeline did  (make pipeline-traces)

Every chart also carries the claims its caption makes ("the load-use penalty
is 2 clocks") as checks against the trace.  If an RTL change moves the timing,
this script stops and says which claim no longer holds, instead of leaving a
caption that is no longer true.

    python3 scripts/gen_pipeline_charts.py            # -> docs/figures/core-2x-*.svg
    python3 scripts/gen_pipeline_charts.py --text     # print the charts as text
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svgkit import Canvas, P, MONO, STAGE, tw  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "figures"
PIPE = OUT / "pipeline"

FIGS = {}

GHOST = ("#f6f6f4", "#c4c4c4", "#9a9a9a")      # fetched, then squashed
TRAP = ("#fdeceb", "#b03a2e", "#6d211a")       # reached WB and did not commit


class Trace:
    """One demo program: its disassembly and what the pipeline did with it."""

    def __init__(self, name: str):
        self.name = name
        self.dis: dict[int, str] = {}
        self.labels: dict[str, int] = {}
        for ln in (PIPE / f"{name}.dis").read_text().splitlines():
            m = re.match(r"^([0-9a-f]+) <(\w+)>:", ln)
            if m:
                self.labels[m.group(2)] = int(m.group(1), 16)
                continue
            m = re.match(r"^\s+([0-9a-f]+):\s+(\S+)\s*(.*)$", ln)
            if m:
                ops = m.group(3).split("#")[0].strip()
                ops = re.sub(r"\s*<[^>]+>", "", ops)          # drop <label+off>
                ops = re.sub(r"\b(8000[0-9a-f]{4})\b", r"0x\1", ops)
                self.dis[int(m.group(1), 16)] = f"{m.group(2):<6} {ops}".rstrip()

        # cycles[n] = {"st": {stage: (serial, pc)}, "commit": bool, "flags": set}
        self.cycles: dict[int, dict] = {}
        for ln in (PIPE / f"{name}.pipe").read_text().splitlines():
            tok = ln.split()
            cyc = {"st": {}, "commit": False, "flags": set()}
            i = 1
            while i < len(tok):
                t = tok[i]
                if t in STAGE:
                    cyc["st"][t] = (int(tok[i + 1]), int(tok[i + 2], 16))
                    i += 3
                elif t == "c":
                    cyc["commit"] = True
                    i += 1
                elif t.startswith("!"):
                    cyc["flags"].add(t[1:])
                    i += 1
                else:
                    raise ValueError(f"{name}.pipe: cannot read {ln!r}")
            self.cycles[int(tok[0])] = cyc

        # inst[serial] = {"pc", "cells": {cycle: stage}, "fate"}
        self.inst: dict[int, dict] = {}
        for n, cyc in self.cycles.items():
            for st, (sid, pc) in cyc["st"].items():
                it = self.inst.setdefault(sid, {"pc": pc, "cells": {}, "fate": "squash"})
                it["cells"][n] = st
                if st == "W":
                    if cyc["commit"]:
                        it["fate"] = "commit"
                    elif "trap" in cyc["flags"]:
                        it["fate"] = "trap"
                    elif "irq" in cyc["flags"]:
                        it["fate"] = "irq"

        begin, end = self.labels["demo_begin"], self.labels["demo_end"]
        self.t0 = min(n for n, c in self.cycles.items()
                      if c["st"].get("F", (0, 0))[1] == begin)
        self.t1 = max(n for n, c in self.cycles.items()
                      if c["commit"] and c["st"]["W"][1] == end - 4)
        # Rows: everything fetched inside the window, in fetch order, except the
        # code after demo_end that simply carries on once the demo is over.
        self.rows = []
        for sid in sorted(self.inst):
            it = self.inst[sid]
            first, last = min(it["cells"]), max(it["cells"])
            if not self.t0 <= first <= self.t1:
                continue
            carries_on = it["fate"] == "commit" or last > self.t1
            in_finish = end <= it["pc"] < self.labels.get("handler", 1 << 64)
            if in_finish and carries_on:
                continue
            self.rows.append(sid)

    # -- queries used by the claims ----------------------------------------
    def pc_of(self, where: int | str) -> int:
        if isinstance(where, int):
            return where
        base, _, off = where.partition("+")
        return self.labels[base] + (int(off, 0) if off else 0)

    def when(self, stage: str, where: int | str, nth: int = 0) -> int:
        """Clock in which the nth execution of an instruction is first in `stage`."""
        pc = self.pc_of(where)
        sids = [s for s in sorted(self.inst) if self.inst[s]["pc"] == pc
                and min(self.inst[s]["cells"]) >= self.t0]
        cyc = [n for n, st in self.inst[sids[nth]]["cells"].items() if st == stage]
        if not cyc:
            raise LookupError(f"{self.name}: {pc:#x} #{nth} is never in {stage}")
        return min(cyc)

    def clock(self, n: int) -> int:
        """The number a chart prints above the column of simulation clock n."""
        return n - self.t0 + 1

    def clocks(self, stage: str, where: int | str, nth: int = 0) -> list[int]:
        """Every chart column in which the nth execution of an instruction is in `stage`."""
        pc = self.pc_of(where)
        sids = [s for s in sorted(self.inst) if self.inst[s]["pc"] == pc
                and min(self.inst[s]["cells"]) >= self.t0]
        return sorted(self.clock(n) for n, st in self.inst[sids[nth]]["cells"].items()
                      if st == stage)

    def flags(self, name: str) -> list[int]:
        """The clocks inside the window in which an event happened."""
        return [n for n in range(self.t0, self.t1 + 1) if name in self.cycles[n]["flags"]]

    def text(self) -> str:
        out = [f"{self.name}: clocks {self.t0}..{self.t1}"]
        for sid in self.rows:
            it = self.inst[sid]
            cells = "".join(f"{it['cells'].get(n, '.'):>2}" for n in range(self.t0, self.t1 + 1))
            out.append(f"  {it['pc']:08x} {self.dis.get(it['pc'], '?'):<26}{cells}  {it['fate']}")
        ev = [f"{n - self.t0 + 1}:{'+'.join(sorted(self.cycles[n]['flags']))}"
              for n in range(self.t0, self.t1 + 1) if self.cycles[n]["flags"]]
        out.append("  events " + " ".join(ev))
        return "\n".join(out)


EVENT_TEXT = {
    "redirect": ("mispredict", "EX redirects fetch"),
    "trap":     ("trap", "taken in WB"),
    "irq":      ("interrupt", "taken in WB"),
    "mret":     ("MRET", "commits"),
}


def draw_chart(t: Trace, title: str, notes: list[str], bus: bool = False) -> Canvas:
    cw, rh = 31, 23
    ncyc = t.t1 - t.t0 + 1
    label = [f"{t.inst[s]['pc']:08x}  {t.dis.get(t.inst[s]['pc'], '(not code)')}" for s in t.rows]
    lw = max(max(tw(s, 10, MONO) for s in label) + 26, 190 if bus else 0)
    events = [(n, f) for n in range(t.t0, t.t1 + 1) for f in sorted(t.cycles[n]["flags"])
              if f in EVENT_TEXT]
    gx, gy = 20 + lw, 78
    grid_h = len(t.rows) * rh
    bus_h = rh + 6 if bus else 0
    ev_h = 34 if events else 0
    notes_h = 16 * len(notes) + 8
    w = max(gx + ncyc * cw + 24, max(tw(s, 10) for s in notes) + 40, 640)
    h = gy + grid_h + bus_h + ev_h + 30 + notes_h + 14
    c = Canvas(w, h)

    c.text(20, 28, title, 14.5, "start", weight="bold")
    c.text(20, 46, f"measured on the RTL  ·  docs/figures/pipeline/{t.name}.S  ·  "
                   f"one column per clock", 9.5, "start", color=P["muted"], italic=True)

    # event columns: a faint band behind the grid
    for n, _ in events:
        x = gx + (n - t.t0) * cw
        c.rect(x, gy - 4, cw, grid_h + bus_h + 8, "#b03a2e", "none", 0, 0, opacity=0.07)

    # clock ruler
    c.text(gx - 12, gy - 10, "clock", 8.5, "end", color=P["muted"])
    for k in range(ncyc):
        c.text(gx + k * cw + cw / 2, gy - 10, str(k + 1), 8.5, family=MONO, color=P["muted"])
    for k in range(ncyc + 1):
        c.line(gx + k * cw, gy - 3, gx + k * cw, gy + grid_h + bus_h, "#e2e2e2", 0.7)

    # rows
    for r, sid in enumerate(t.rows):
        it = t.inst[sid]
        y = gy + r * rh
        dead = it["fate"] == "squash"
        c.text(20, y + rh / 2 + 3.5, label[r], 10, "start", MONO,
               color=GHOST[2] if dead else P["ink"])
        c.line(20, y + rh, gx + ncyc * cw, y + rh, "#eeeeee", 0.7)
        for n, st in it["cells"].items():
            if not t.t0 <= n <= t.t1:
                continue
            name, fill, stroke, tcol = STAGE[st]
            if dead:
                fill, stroke, tcol = GHOST
            elif st == "W" and it["fate"] in ("trap", "irq"):
                fill, stroke, tcol = TRAP
            x = gx + (n - t.t0) * cw
            c.rect(x + 2, y + 3, cw - 4, rh - 6, fill, stroke, 1.1, 3)
            c.text(x + cw / 2, y + rh / 2 + 3.2, name, 8.6 if st != "M" else 7.8,
                   weight="bold", color=tcol)

    y = gy + grid_h
    if bus:
        c.text(gx - 12, y + 6 + rh / 2 + 3.5, "data bus request (dmem)", 9, "end",
               color=P["muted"])
        for n in range(t.t0, t.t1 + 1):
            for f, lab in (("dmem-rd", "rd"), ("dmem-wr", "wr")):
                if f in t.cycles[n]["flags"]:
                    x = gx + (n - t.t0) * cw
                    c.rect(x + 2, y + 9, cw - 4, rh - 6, "#ffffff", "#3f7a45", 1.1, 3)
                    c.text(x + cw / 2, y + 6 + rh / 2 + 3.2, lab, 8.6, weight="bold",
                           color="#1d4423", family=MONO)
        y += bus_h

    if events:
        for n, f in events:
            x = gx + (n - t.t0) * cw + cw / 2
            head, sub = EVENT_TEXT[f]
            c.text(x, y + 14, head, 8.8, weight="bold", color=P["accent"])
            c.text(x, y + 25, sub, 8.2, color=P["accent"])
        y += ev_h

    # legend
    y += 16
    x = 20
    for st in "FDXMW":
        name, fill, stroke, tcol = STAGE[st]
        c.rect(x, y - 10, 26, 14, fill, stroke, 1.0, 3)
        c.text(x + 13, y + 0.5, name, 7.8, weight="bold", color=tcol)
        x += 32
    x += 10
    fates = {t.inst[s]["fate"] for s in t.rows}
    for show, style, lab, txt in (
            ("squash" in fates, GHOST, "EX", "fetched, then squashed"),
            (fates & {"trap", "irq"}, TRAP, "WB", "reached WB and did not commit")):
        if not show:
            continue
        c.rect(x, y - 10, 26, 14, style[0], style[1], 1.0, 3)
        c.text(x + 13, y + 0.5, lab, 7.8, weight="bold", color=style[2])
        c.text(x + 32, y + 1, txt, 8.8, "start", color=P["muted"])
        x += 44 + tw(txt, 8.8)
    y += 14

    for i, s in enumerate(notes):
        c.text(20, y + 14 + i * 16, s, 10, "start", color=P["ink"])
    return c


# name -> (figure, title, notes, bus strip?, claims)
# A claim is (text, function of the Trace returning True when the text holds).
# The notes may only say what a claim checks, or what the trace cannot show
# and the RTL fixes by construction.  A claim that starts with a file name in
# brackets guards clock numbers that page quotes in its prose: if it fails,
# correct the page as well.
CHARTS = {
    "forward": (
        "core-21-chart-forward", "Forwarding: dependent instructions, back to back", [
            "Each instruction uses the result of the one before it, and none of them waits.",
            "The value comes from the EX/MEM register, one clock after it was computed, "
            "not from the register file.",
        ], False, [
            ("dependent instructions commit on consecutive clocks",
             lambda t: [t.when("W", f"demo_begin+{4 * i}") for i in range(5)]
             == list(range(t.when("W", "demo_begin"), t.when("W", "demo_begin") + 5))),
        ]),
    "loaduse": (
        "core-22-chart-loaduse", "Load-use: the instruction after a load waits two clocks", [
            "A load's data exists only when the load reaches WB, and there is no forwarding "
            "path out of MEM.",
            "So the first addi waits in ID for two extra clocks.  The second addi depends on "
            "an ALU result and follows at full speed.",
        ], True, [
            ("the user of a load enters EX 3 clocks after the load (2 lost)",
             lambda t: t.when("X", "demo_begin+4") - t.when("X", "demo_begin") == 3),
            ("the load makes exactly one read request, while it is in MEM",
             lambda t: t.flags("dmem-rd") == [t.when("M", "demo_begin")]),
        ]),
    "storeload": (
        "core-23-chart-storeload", "Store, then load the same address: the store buffer answers", [
            "The store sits in the store buffer until it commits in WB, and is written to "
            "memory one clock later.",
            "The load is in MEM while the store is still buffered.  It takes all eight bytes "
            "from the buffer: no read request is made.",
        ], True, [
            ("no read request is made", lambda t: t.flags("dmem-rd") == []),
            ("the store is written the clock after it commits",
             lambda t: t.flags("dmem-wr") == [t.when("W", "demo_begin") + 1]),
            ("the load is in MEM while the store is in WB",
             lambda t: t.when("M", "demo_begin+4") == t.when("W", "demo_begin")),
        ]),
    "branch": (
        "core-24-chart-branch", "A mispredicted branch costs two clocks", [
            "Forward branches are predicted not taken.  The first one (beqz) is not taken, "
            "and costs nothing.  The second (bnez) is taken.",
            "EX finds out and redirects fetch in the same clock.  The wrong-path instruction "
            "behind the branch is never issued to EX.",
        ], False, [
            ("the target enters EX 3 clocks after the branch (2 lost)",
             lambda t: t.when("X", "demo_begin+0x18") - t.when("X", "demo_begin+8") == 3),
            ("there is exactly one redirect, with the taken branch in EX",
             lambda t: t.flags("redirect") == [t.when("X", "demo_begin+8")]),
            ("(docs/core/hazards.md) the redirect is on clock 5 and the target is fetched on 6",
             lambda t: t.clock(t.flags("redirect")[0]) == 5
             and t.clock(t.when("F", "demo_begin+0x18")) == 6),
        ]),
    "loop": (
        "core-25-chart-loop", "A loop: a predicted-taken branch costs one clock, the exit two", [
            "Backward branches are predicted taken.  Fetch sees the bnez in IF/ID and goes "
            "back to the top of the loop: one clock lost, no redirect.",
            "On the last iteration the branch falls through.  That is a mispredict, and EX "
            "redirects fetch to the instruction after the loop.",
        ], False, [
            ("a correctly predicted taken branch loses 1 clock",
             lambda t: t.when("X", "demo_begin", 1) - t.when("X", "demo_begin+4", 0) == 2),
            ("the loop exit loses 2 clocks",
             lambda t: t.when("X", "demo_begin+8") - t.when("X", "demo_begin+4", 1) == 3),
            ("the only redirect is the loop exit",
             lambda t: t.flags("redirect") == [t.when("X", "demo_begin+4", 1)]),
        ]),
    "csr": (
        "core-26-chart-csr", "A CSR instruction waits until nothing is ahead of it", [
            "csrrw stays in ID until every older instruction has committed.  The instructions "
            "behind it cannot pass, and follow as soon as it moves.",
            "That is what makes it safe to read the CSR in EX and write it in WB, two clocks "
            "apart: nothing older is left that could change it.",
        ], False, [
            ("the CSR instruction enters EX 2 clocks after the previous instruction commits",
             lambda t: t.when("X", "demo_begin+8") - t.when("W", "demo_begin+4") == 2),
            ("the next instruction enters EX right behind it",
             lambda t: t.when("X", "demo_begin+12") - t.when("X", "demo_begin+8") == 1),
        ]),
    "trap": (
        "core-27-chart-trap", "A trap, and the return from it", [
            "ecall reaches WB and traps instead of committing.  Everything younger is "
            "squashed, and the handler's first instruction is in ID three clocks later.",
            "mret is the same in the other direction: it commits, the pipeline is flushed, "
            "and fetch resumes at mepc, which the handler moved past the ecall.",
        ], False, [
            ("the handler is fetched 2 clocks after the trap and is in ID after 3",
             lambda t: t.when("F", "handler") - t.flags("trap")[0] == 2
             and t.when("D", "handler") - t.flags("trap")[0] == 3),
            ("execution resumes after the ecall, 2 clocks after mret",
             lambda t: t.when("F", "demo_begin+8", 1) - t.flags("mret")[0] == 2),
            ("(docs/core/traps.md) ecall waits in ID on clocks 3 to 6 and traps on 9; the "
             "handler is fetched on 11; mret commits on 24; execution resumes on 26",
             lambda t: t.clocks("D", "demo_begin+4") == [3, 4, 5, 6]
             and t.clock(t.flags("trap")[0]) == 9 and t.clock(t.when("F", "handler")) == 11
             and t.clock(t.flags("mret")[0]) == 24
             and t.clock(t.when("F", "demo_begin+8", 1)) == 26),
        ]),
    "interrupt": (
        "core-28-chart-interrupt", "An interrupt is taken in WB, in place of a commit", [
            "The store sets msip in the CLINT.  When the interrupt is pending, WB takes it "
            "instead of committing the instruction it holds.",
            "That instruction has not executed, so mepc points at it, and after mret it is "
            "fetched and run again.",
            "The handler's store, which clears msip, has to reach the CLINT before mret may "
            "leave ID: mret waits for an empty store buffer.",
        ], True, [
            ("the instruction in WB when the interrupt is taken is fetched again after mret",
             lambda t: t.cycles[t.flags("irq")[0]]["st"]["W"][1]
             == t.cycles[t.flags("mret")[0] + 2]["st"]["F"][1]),
            ("the handler is fetched 2 clocks after the interrupt",
             lambda t: t.when("F", "handler") - t.flags("irq")[0] == 2),
            ("mret leaves ID only after the handler's store has gone out",
             lambda t: t.when("X", "handler+4") > t.flags("dmem-wr")[1]),
            ("(docs/core/traps.md) the store commits on clock 5 and is written on 6; the "
             "interrupt is taken on 9; mret is in ID on clocks 13 to 21; execution resumes on 26",
             lambda t: t.clock(t.when("W", "demo_begin")) == 5
             and t.clock(t.flags("dmem-wr")[0]) == 6 and t.clock(t.flags("irq")[0]) == 9
             and t.clocks("D", "handler+4") == list(range(13, 22))
             and t.clock(t.when("F", "demo_begin+0x10", 1)) == 26),
        ]),
}


def make_chart(name):
    figname, title, notes, bus, claims = CHARTS[name]

    def draw():
        t = Trace(name)
        for text, holds in claims:
            if not holds(t):
                sys.exit(f"error: {name}: the trace no longer shows that {text}.\n"
                         f"       Fix the caption and the claim in scripts/gen_pipeline_charts.py, "
                         f"and the pages that quote it.\n{t.text()}")
        return draw_chart(t, title, notes, bus)
    FIGS[figname] = draw


for _name in CHARTS:
    make_chart(_name)


# ===========================================================================
def main():
    ap = argparse.ArgumentParser(description=__doc__.strip().split("\n")[0])
    ap.add_argument("--text", action="store_true", help="print the charts as text instead")
    args = ap.parse_args()
    if args.text:
        for name in CHARTS:
            print(Trace(name).text(), "\n")
        return
    OUT.mkdir(parents=True, exist_ok=True)
    for name in sorted(FIGS):
        path = OUT / f"{name}.svg"
        FIGS[name]().save(path)
        print(f"  {path.relative_to(ROOT)}")
    print(f"\n{len(FIGS)} pipeline charts written to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
