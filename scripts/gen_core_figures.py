#!/usr/bin/env python3
# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
"""
Draw the block diagrams of the S1 core documentation (docs/figures/core-0x-*.svg):
the pipeline, s1_cpu, one figure per stage, the CSR subsystem, the forwarding
paths and the ACT4 harness.

They show the core as it is built.  The module, port and signal names on them
are the RTL's, so when you rename a port or move a block, change it here too
and run `make figures`.

The pipeline *charts* (core-2x-*.svg) are a different thing: they are measured
on the RTL, by scripts/gen_pipeline_charts.py.

    python3 scripts/gen_core_figures.py               # -> docs/figures/core-0x-*.svg
    python3 scripts/gen_core_figures.py --only fetch  # just the figures matching a name
"""
from __future__ import annotations

import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svgkit import (Canvas, P, MONO, SANS, STAGE,  # noqa: E402
                    title, mono, note, stage, blk, regbar, wire)

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "figures"

FIGS = {}


def fig(name):
    def deco(fn):
        FIGS[name] = fn
        return fn
    return deco


ORANGE, PURPLE, GREEN, BLUE, TEAL = "#b5711f", "#6b4c9a", "#3f7a45", "#3b5b8c", "#3f7f95"
RED = P["accent"]


# ---------------------------------------------------------------------------
@fig("core-01-pipeline")
def _():
    c = Canvas(1130, 732)
    title(c, "The S1 pipeline", "rtl/core/s1_core.sv  ·  the dark bar on a stage is the pipeline "
          "register it owns  ·  WB has none: it is combinational")

    X = [40, 250, 460, 670, 880]
    W, Y, H = 160, 132, 124
    stage(c, X[0], Y, W, H, "F", "s1_fetch",
          ["pc, next-pc select", "realign 16/32-bit", "s1_rvc_expand", "BTFN prediction"])
    stage(c, X[1], Y, W, H, "D", "s1_id",
          ["s1_decode", "s1_hazard", "operand select", "serialise CSR/SYSTEM"])
    stage(c, X[2], Y, W, H, "X", "s1_execute",
          ["s1_alu", "branch resolve", "CSR read, new value", "exceptions"])
    stage(c, X[3], Y, W, H, "M", "s1_mem",
          ["PMA / PMP / alignment", "store buffer", "load, LR/SC, AMO", "fences"])
    stage(c, X[4], Y, W, H, "W", "s1_wb",
          ["the commit point", "traps, interrupts", "MRET, FENCE.I", "RVFI"], reg=False)
    regs = [("IF/ID", "fetch_rsp_t"), ("ID/EX", "id_ex_t"), ("EX/MEM", "ex_mem_t"),
            ("MEM/WB", "mem_wb_t")]
    for i, (name, typ) in enumerate(regs):
        x0, x1 = X[i] + W, X[i + 1]
        c.arrow(x0 + 1, Y + H / 2, x1 - 1, Y + H / 2, sw=2.0)
        c.text((x0 + x1) / 2, Y + H + 15, name, 9.5, weight="bold")
        mono(c, (x0 + x1) / 2, Y + H + 27, typ, size=8.2, color=P["muted"])

    # memory ports, on top
    wire(c, [(X[0] + 60, Y), (X[0] + 60, Y - 42)], BLUE, 1.8, both=True)
    mono(c, X[0] + 60, Y - 58, "imem_*", color=BLUE, weight="bold")
    c.text(X[0] + 60, Y - 47, "I2 MEM-REQ · fetch", 8.6, color=BLUE)
    wire(c, [(X[3] + 34, Y), (X[3] + 34, Y - 42)], GREEN, 1.8, both=True)
    mono(c, X[3] + 34, Y - 58, "dmem_*", color=GREEN, weight="bold")
    c.text(X[3] + 34, Y - 47, "I2 MEM-REQ · data", 8.6, color=GREEN)
    wire(c, [(X[3] + 132, Y), (X[3] + 132, Y - 42)], GREEN, 1.4, both=True)
    mono(c, X[3] + 140, Y - 58, "chk_* out", "start", color=GREEN)
    mono(c, X[3] + 140, Y - 47, "pma_i, pma_fault_i, pmp_allow_i", "start", color=GREEN)

    # forwarding: EX/MEM register -> ID
    wire(c, [(X[2] + W - 9, Y + 8), (X[2] + W - 9, Y - 18), (X[1] + 90, Y - 18), (X[1] + 90, Y)],
         ORANGE, 1.5)
    c.text((X[1] + 90 + X[2] + W - 9) / 2, Y - 23, "forward: exmem_i.result", 8.8, color=ORANGE)
    # store-buffer commit: WB -> MEM
    wire(c, [(X[4] + 40, Y), (X[4] + 40, Y - 18), (X[3] + 84, Y - 18), (X[3] + 84, Y)],
         PURPLE, 1.5)
    c.text(X[4] - 22, Y - 23, "sb_commit", 8.8, color=PURPLE)

    # register file
    ry = Y + H + 62
    blk(c, X[1], ry, W, 46, "D", "s1_regfile", "x1–x31 · 2 read ports", MONO)
    wire(c, [(X[0] + 60, Y + H), (X[0] + 60, ry + 23), (X[1], ry + 23)], BLUE, 1.4)
    mono(c, X[0] + 70, ry + 38, "nxt_rs1/rs2_addr", "start", color=BLUE)
    c.text(X[0] + 70, ry + 50, "read address, one clock early", 8.4, "start", color=BLUE)
    wire(c, [(X[1] + 48, ry), (X[1] + 48, Y + H)], TEAL, 1.4)
    c.text(X[1] + 54, ry - 20, "rs1, rs2", 8.6, "start", color=TEAL)
    wire(c, [(X[4] + 40, Y + H), (X[4] + 40, ry + 23), (X[1] + W, ry + 23)], PURPLE, 1.5)
    mono(c, X[2] + 150, ry + 17, "rf_wr", color=PURPLE, weight="bold")
    c.text(X[2] + 150, ry + 38, "the architectural register write", 8.6, color=PURPLE)

    # what is outside s1_core
    by = ry + 84
    c.text(40, by - 10, "OUTSIDE s1_core, AT ITS PORTS  (s1_cpu closes them)", 8.6, "start",
           weight="bold", color=P["muted"])
    blk(c, X[0], by, 180, 50, "ghost", "coprocessor  x_*", "MXIF port · tied off")
    blk(c, X[1] - 10, by, 180, 50, "ghost", "multiplier / divider  md_*",
        "nothing attached · RV64M illegal")
    blk(c, X[2], by, X[4] + W - X[2], 50, "periph", "s1_csr",
        "CSR file · trap unit · interrupt priority", MONO)
    wire(c, [(X[2] + 60, Y + H), (X[2] + 60, by)], ORANGE, 1.4, both=True)
    mono(c, X[2] + 68, by - 24, "csr_addr/re/we  ▸", "start", color=ORANGE)
    mono(c, X[2] + 68, by - 12, "◂  csr_rdata, csr_illegal", "start", color=ORANGE)
    wire(c, [(X[4] + 110, Y + H), (X[4] + 110, by)], PURPLE, 1.4, both=True)
    mono(c, X[4] + 102, by - 36, "csr_commit, trap_req, mret, instret  ▸", "end", color=PURPLE)
    mono(c, X[4] + 102, by - 24, "◂  trap_vec, mepc", "end", color=PURPLE)
    mono(c, X[4] + 102, by - 12, "◂  irq_valid, irq_code, priv, priv_data", "end", color=PURPLE)
    c.arrow(X[4] + W, Y + 40, X[4] + W + 34, Y + 40, color=PURPLE, sw=1.4)
    mono(c, X[4] + W + 38, Y + 43, "rvfi_o", "start", color=PURPLE)
    c.arrow(X[4] + W, Y + 70, X[4] + W + 34, Y + 70, color=PURPLE, sw=1.4)
    mono(c, X[4] + W + 38, Y + 73, "fence_i_o", "start", color=PURPLE)

    # ---- control panel -----------------------------------------------------
    py = by + 96
    c.line(20, py - 26, 1110, py - 26, P["faint"], 0.8)
    c.text(20, py - 6, "Who redirects fetch, and who flushes", 11.5, "start", weight="bold")
    MX = [150, 320, 490, 660, 830]
    my, mw, mh = py + 44, 110, 34
    for i, st in enumerate("FDXMW"):
        name, fill, stroke, tcol = STAGE[st]
        c.rect(MX[i], my, mw, mh, fill, stroke, 1.3, 5)
        c.text(MX[i] + mw / 2, my + mh / 2 + 4.5, name, 12, weight="bold", color=tcol)
        if i:
            c.arrow(MX[i - 1] + mw, my + mh / 2, MX[i] - 1, my + mh / 2, sw=1.4, size="s")
    # EX redirect
    wire(c, [(MX[2] + 55, my), (MX[2] + 55, my - 20), (MX[0] + 70, my - 20), (MX[0] + 70, my)],
         ORANGE, 1.7)
    mono(c, (MX[0] + MX[2]) / 2 + 62, my - 25, "ex_redirect", color=ORANGE, weight="bold")
    # WB flush (dashed) and redirect
    fy = my + mh + 20
    wire(c, [(MX[4] + 40, my + mh), (MX[4] + 40, fy), (MX[1] + 55, fy), (MX[1] + 55, my + mh)],
         RED, 1.5, dash="5 3")
    for i in (2, 3):
        wire(c, [(MX[i] + 55, fy), (MX[i] + 55, my + mh)], RED, 1.5, dash="5 3")
    c.rect(MX[3] + 48, fy - 14, 14, 9, "#ffffff", RED, 1.2, 1)
    mono(c, MX[3] + 68, fy - 6, "mem_flush_q", "start", 8.2, RED)
    mono(c, MX[4] + 48, fy - 6, "wb_flush", "start", color=RED, weight="bold")
    ry2 = fy + 22
    wire(c, [(MX[4] + 80, my + mh), (MX[4] + 80, ry2), (MX[0] + 55, ry2), (MX[0] + 55, my + mh)],
         PURPLE, 1.7)
    mono(c, MX[4] + 88, ry2 - 6, "wb_redirect", "start", color=PURPLE, weight="bold")

    ly = ry2 + 30
    rows = [
        (ORANGE, None, "ex_redirect", "a mispredicted branch, or any JALR.  Combinational into the "
         "fetch address; ID does not issue the wrong-path instruction it holds.  2 clocks lost."),
        (RED, "5 3", "wb_flush", "a trap, an interrupt, MRET or FENCE.I in WB.  ID and EX drop what "
         "they hold at once; MEM does one clock later, through the register mem_flush_q."),
        (PURPLE, None, "wb_redirect", "where fetch resumes after a flush: the trap vector, mepc, or "
         "the instruction after a FENCE.I.  Fetch empties IF/ID; the request goes out next clock."),
    ]
    for i, (col, dash, name, txt) in enumerate(rows):
        yy = ly + i * 17
        c.line(20, yy - 3, 50, yy - 3, col, 2.0, dash)
        mono(c, 58, yy, name, "start", 9, col, "bold")
        c.text(140, yy, txt, 9.3, "start", color=P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-02-cpu")
def _():
    c = Canvas(1040, 470)
    title(c, "s1_cpu: the pipeline and the CSR subsystem",
          "rtl/core/s1_cpu.sv  ·  the module an SoC instantiates")
    gx, gy, gw, gh = 200, 70, 640, 350
    c.group(gx, gy, gw, gh, "s1_cpu", "plain")
    cx, cy, cw_, ch = gx + 30, gy + 40, 250, 210
    blk(c, cx, cy, cw_, ch, "F", [], None)
    mono(c, cx + 14, cy + 22, "u_core : s1_core", "start", 10.5, STAGE["F"][3], "bold")
    for i, st in enumerate("FDXMW"):
        name, fill, stroke, tcol = STAGE[st]
        c.rect(cx + 14 + i * 45, cy + 80, 40, 30, fill, stroke, 1.2, 4)
        c.text(cx + 34 + i * 45, cy + 99, name, 9.5 if st != "M" else 8.6, weight="bold",
               color=tcol)
    note(c, cx + 14, cy + 140, ["the five-stage pipeline", "RV64IAC, machine mode",
                                "MXIF_EN = RV64M_EN = ZICBO_EN = 0"], 9, STAGE["F"][3])
    sx, sw_ = gx + gw - 30 - 200, 200
    blk(c, sx, cy, sw_, ch, "periph", [], None)
    mono(c, sx + 14, cy + 22, "u_csr : s1_csr", "start", 10.5, weight="bold")
    note(c, sx + 14, cy + 60, ["s1_csr_file", "s1_trap_unit", "s1_irq_prio"], 9.6, P["ink"])
    note(c, sx + 14, cy + 124, ["misa is computed from the", "same constants that enable",
                                "each extension"], 9)

    # between the two
    x0, x1 = cx + cw_, sx
    rows = [("csr_addr, csr_re, csr_we", 1, ORANGE), ("csr_rdata, csr_illegal", 0, ORANGE),
            ("csr_commit", 1, PURPLE), ("trap_req, mret", 1, PURPLE),
            ("trap_vec, mepc", 0, PURPLE), ("irq_valid, irq_code", 0, PURPLE),
            ("priv, priv_data", 0, P["line"]), ("instret", 1, PURPLE)]
    for i, (name, fwd, col) in enumerate(rows):
        yy = cy + 26 + i * 24.5
        if fwd:
            c.arrow(x0, yy, x1 - 1, yy, color=col, sw=1.4, size="s")
        else:
            c.arrow(x1, yy, x0 + 1, yy, color=col, sw=1.4, size="s")
        mono(c, (x0 + x1) / 2, yy - 4.5, name, size=8, color=col)
    c.text((x0 + x1) / 2, cy + ch + 14, "orange: from EX   purple: from WB", 8.4,
           color=P["muted"], italic=True)

    # tie-offs
    ty = cy + ch + 30
    for i, (a, b) in enumerate((("pmp_allow_i = 1", "no PMP"), ("md_done_i = 1", "no mul/div"),
                                ("x_* = 0", "no coprocessor"))):
        bx = cx + i * 86
        blk(c, bx, ty, 78, 40, "ghost", a, b, MONO, 7.6)
        wire(c, [(bx + 39, ty), (bx + 39, cy + ch)], P["faint"], 1.1, "3 2", size="s")

    # the outside
    def port(yy, name, kind, sub=None, colour=BLUE):
        xa, xb = gx - 60, cx
        if kind == "io":
            wire(c, [(xa, yy), (xb, yy)], colour, 1.7, both=True)
        elif kind == "out":
            wire(c, [(xb, yy), (xa, yy)], colour, 1.4)
        else:
            wire(c, [(xa, yy), (xb, yy)], colour, 1.4)
        mono(c, xa - 8, yy + (0 if sub else 3), name, "end", 9, colour, "bold")
        if sub:
            c.text(xa - 8, yy + 11, sub, 8.4, "end", color=colour)

    port(cy + 28, "imem_*", "io", "I2 MEM-REQ, fetch")
    port(cy + 66, "dmem_*", "io", "I2 MEM-REQ, data", GREEN)
    port(cy + 104, "chk_*", "out", "the access in MEM", GREEN)
    port(cy + 134, "pma_i, pma_fault_i", "in", "same clock", GREEN)
    port(cy + 166, "rvfi_o", "out", None, PURPLE)
    port(cy + 186, "fence_i_o", "out", None, PURPLE)
    port(cy + 206, "store_err_o", "out", None, GREEN)
    for i, name in enumerate(("irq_m_ext_i", "irq_m_timer_i", "irq_m_soft_i")):
        yy = cy + 40 + i * 30
        wire(c, [(gx + gw + 60, yy), (sx + sw_, yy)], RED, 1.4)
        mono(c, gx + gw + 66, yy + 3, name, "start", 9, RED, "bold")
    note(c, gx + gw + 66, cy + 122, ["I7: level-sensitive", "PLIC, CLINT mtip,", "CLINT msip"],
         8.6)
    return c


# ---------------------------------------------------------------------------
@fig("core-03-fetch")
def _():
    c = Canvas(1130, 470)
    title(c, "IF: the fetch stage", "rtl/core/s1_fetch.sv  ·  everything a new branch predictor "
          "or an I-cache has to touch is in here")
    _, fill, stroke, tcol = STAGE["F"]
    c.group(150, 132, 800, 214, None, "plain")
    mono(c, 162, 150, "s1_fetch", "start", 10.5, tcol, "bold")
    y, h = 170, 72
    blk(c, 170, y, 130, h, "F", "next pc", ["redirect, else", "prediction, else", "next beat"])
    blk(c, 350, y - 108, 150, 56, "mem", "instruction memory", "an I-cache goes here")
    blk(c, 350, y, 150, h, "F", "realign buffer", ["8 parcels of 16 bits", "+ this clock's beat"])
    blk(c, 540, y, 110, h, "F", "head", ["1 parcel (RVC)", "or 2 (32-bit)"])
    blk(c, 690, y, 120, h, "F", "s1_rvc_expand", ["16-bit → 32-bit"], MONO, 9.6)
    blk(c, 690, y + 96, 120, 50, "F", "BTFN", ["backward, JAL: taken"])
    regbar(c, 880, y - 8, h + 16, "F", "IF/ID", "fetch_rsp_t")
    blk(c, 1000, y, 100, h, "D", "ID", "s1_id", size=13)

    # request up to memory, response down into the buffer
    wire(c, [(235, y), (235, y - 80), (350, y - 80)], BLUE, 1.6)
    mono(c, 242, y - 86, "imem_req", "start", color=BLUE, weight="bold")
    c.text(242, y - 66, "one 8-byte beat,", 8.4, "start", color=BLUE)
    c.text(242, y - 55, "one outstanding", 8.4, "start", color=BLUE)
    wire(c, [(425, y - 52), (425, y)], BLUE, 1.6)
    mono(c, 433, y - 30, "imem_rsp", "start", color=BLUE, weight="bold")
    c.text(433, y - 18, "up to 4 parcels, each with its err bit", 8.4, "start", color=BLUE)
    c.arrow(500, y + h / 2, 539, y + h / 2, sw=1.6)
    c.arrow(650, y + h / 2, 689, y + h / 2, sw=1.6)
    c.arrow(810, y + h / 2, 879, y + h / 2, sw=1.6)
    c.arrow(892, y + h / 2, 999, y + h / 2, sw=2.0)
    mono(c, 946, y + h / 2 - 12, "valid / ready", size=8)
    # BTFN reads IF/ID, steers next pc
    wire(c, [(886, y + h + 8), (886, y + 121), (810, y + 121)], BLUE, 1.3)
    wire(c, [(690, y + 121), (235, y + 121), (235, y + h)], BLUE, 1.3)
    c.text(412, y + 115, "predicted taken: pc + imm, the clock after the branch is in IF/ID",
           8.6, color=BLUE)
    # redirects in
    for i, (name, sub, col) in enumerate((
            ("ex_redirect", "same clock", ORANGE),
            ("retire_redirect", "next clock", PURPLE),
            ("priv_i", "per request", P["line"]))):
        yy = y + 12 + i * 24
        wire(c, [(112, yy), (170, yy)], col, 1.5)
        mono(c, 106, yy - 1, name, "end", 8.8, col, "bold")
        c.text(106, yy + 9, sub, 7.8, "end", color=col)
    # register file read address
    wire(c, [(750, y + h), (750, y + 84)], P["line"], 1.2, size="s")
    wire(c, [(840, y + h / 2), (840, y + 190), (790, y + 190)], TEAL, 1.3)
    blk(c, 640, y + 172, 150, 36, "D", "s1_regfile", None, MONO, 9.6)
    mono(c, 854, y + 172, "nxt_rs1_addr, nxt_rs2_addr", "start", color=TEAL)
    note(c, 854, y + 186, ["rs1, rs2 of the instruction about to enter IF/ID:",
                           "the register file needs the address a clock early"], 8.6)
    note(c, 20, 416, [
        "A sequential stream delivers one instruction per clock at every alignment.  A 32-bit "
        "instruction that straddles two beats is not a special case: it is two parcels.",
        "A request is issued only while the buffer has room for its four parcels, so the "
        "request path never depends on whether ID is ready.",
        "After an instruction with a fetch fault is delivered, fetch stops until the next "
        "redirect.",
    ], 9.3, P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-04-decode")
def _():
    c = Canvas(1130, 570)
    title(c, "ID: decode, operands and issue", "rtl/core/s1_id.sv with s1_decode.sv and "
          "s1_hazard.sv  ·  the only stage that decides whether an instruction may move")
    tcol = STAGE["D"][3]
    regbar(c, 60, 122, 250, "F", "IF/ID", "fetch_rsp_t")
    c.group(130, 86, 660, 226, None, "plain")
    mono(c, 142, 104, "s1_id", "start", 10.5, tcol, "bold")
    blk(c, 160, 122, 190, 62, "D", "s1_decode", ["instr → decoded_op_t", "what it reads, writes, does"],
        MONO, 9.8)
    blk(c, 160, 212, 190, 70, "D", "s1_hazard", ["who is the youngest older", "writer of rs1, of rs2?"],
        MONO, 9.8)
    blk(c, 430, 122, 190, 76, "D", "issue", ["ID/EX free, no stall, no flush,", "no redirect.  CSR / SYSTEM:",
                                              "only when nothing is ahead"])
    blk(c, 430, 216, 190, 78, "D", "operand select", ["the register file, or", "exmem_i.result (writer in MEM),",
                                                       "or marked FWD_EXMEM (writer in EX)"])
    blk(c, 430, 340, 190, 44, "D", "s1_regfile", ["a commit this clock is bypassed"], MONO, 9.8)
    regbar(c, 712, 134, 160, "D", "ID/EX", "id_ex_t")
    blk(c, 880, 180, 100, 70, "X", "EX", "s1_execute", size=13)

    for yy in (153, 247):
        c.arrow(72, yy, 159, yy, sw=1.6)
    c.arrow(350, 153, 429, 153, sw=1.4)
    c.arrow(350, 256, 429, 256, sw=1.4)
    mono(c, 390, 250, "from_ex", size=7.8, color=TEAL)
    mono(c, 390, 268, "from_mem", size=7.8, color=TEAL)
    wire(c, [(255, 212), (255, 198), (400, 198), (400, 180), (429, 180)], TEAL, 1.3)
    mono(c, 330, 194, "stall", size=8.2, color=TEAL, weight="bold")
    wire(c, [(525, 340), (525, 295)], TEAL, 1.4)
    mono(c, 533, 326, "rs1_data_i, rs2_data_i", "start", size=8, color=TEAL)
    wire(c, [(66, 372), (66, 400), (300, 400), (300, 362), (429, 362)], BLUE, 1.2, "4 3")
    c.text(310, 396, "read address, given by fetch the clock before", 8.2, "start", color=BLUE)
    c.arrow(620, 255, 711, 255, sw=1.6)
    mono(c, 666, 249, "rs1_val, rs2_val", size=7.6)
    mono(c, 666, 267, "rs1_fwd, rs2_fwd", size=7.6)
    c.arrow(620, 160, 711, 160, sw=1.6)
    mono(c, 666, 154, "ex_valid_o", size=7.6)
    mono(c, 666, 172, "op (decoded)", size=7.6)
    c.arrow(724, 215, 879, 215, sw=2.0)
    mono(c, 802, 206, "valid / ready", size=8)

    # what comes back from the stages ahead
    rows = [(ORANGE, "the instruction in EX", "ID/EX itself: its rd, whether it writes rd, whether "
             "it is a load"),
            (ORANGE, "exmem_valid_i, exmem_i", "EX/MEM: the same, and its result"),
            (GREEN, "memwb_pend_i, memwb_rd_i", "a MEM/WB entry still waiting for its data"),
            (P["line"], "downstream_busy_i", "EX/MEM, MEM/WB or the store buffer is not empty"),
            (RED, "flush_i", "WB flush: issue nothing, clear ID/EX"),
            (ORANGE, "ex_redirect_valid_i", "mispredict: the instruction in IF/ID is on the wrong "
             "path and is not issued")]
    c.text(20, 432, "WHAT ID SEES OF THE STAGES AHEAD", 8.4, "start", weight="bold",
           color=P["muted"])
    for i, (col, name, txt) in enumerate(rows):
        yy = 449 + i * 15
        mono(c, 20, yy, name, "start", 8.6, col, "bold")
        c.text(190, yy, txt, 9, "start", color=P["ink"])
    note(c, 620, 449, [
        "A load, LR, SC or AMO ahead has no result until it commits,",
        "so its user stalls here: the load-use penalty is 2 clocks.",
        "A CSR or SYSTEM instruction is issued only into an empty",
        "pipeline with a drained store buffer: nothing older is left.",
        "x0 never creates a dependence, and an instruction with a",
        "fetch exception reads nothing, so neither can stall.",
    ], 9.2, P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-05-execute")
def _():
    c = Canvas(1130, 530)
    title(c, "EX: execute", "rtl/core/s1_execute.sv with s1_alu.sv  ·  changes no architectural "
          "state: everything it decides travels to WB")
    tcol = STAGE["X"][3]
    regbar(c, 60, 132, 270, "D", "ID/EX", "id_ex_t")
    c.group(130, 76, 650, 360, None, "plain")
    mono(c, 142, 94, "s1_execute", "start", 10.5, tcol, "bold")
    blk(c, 160, 132, 150, 76, "X", "operands", ["FWD_RF: value from ID", "FWD_EXMEM: own",
                                                "EX/MEM result"])
    blk(c, 360, 132, 130, 76, "X", "s1_alu", ["A: rs1 or pc", "B: rs2 or imm"], MONO, 9.8)
    blk(c, 360, 232, 130, 76, "X", "branch", ["compare rs1, rs2", "pc + imm, pc + len",
                                              "against pred_taken"])
    blk(c, 160, 332, 150, 76, "X", "CSR", ["RW: src", "RS: old | src", "RC: old & ~src"])
    blk(c, 360, 332, 130, 76, "X", "exceptions", ["fetch fault, illegal,", "bad CSR, xRET,",
                                                  "ECALL, EBREAK"])
    blk(c, 550, 132, 150, 100, "X", "result", ["ALU result (= mem_addr)", "JAL/JALR: pc + len",
                                               "CSR: the old value", "(mul/div: md_result_i)"])
    regbar(c, 730, 132, 276, "X", "EX/MEM", "ex_mem_t")
    blk(c, 890, 230, 100, 70, "M", "MEM", "s1_mem", size=13)

    c.arrow(72, 170, 159, 170, sw=1.6)
    c.arrow(310, 170, 359, 170, sw=1.5)
    c.arrow(490, 170, 549, 170, sw=1.5)
    c.arrow(700, 182, 729, 182, sw=1.6)
    wire(c, [(335, 170), (335, 270), (359, 270)], P["line"], 1.3)
    wire(c, [(235, 208), (235, 331)], P["line"], 1.3)
    c.arrow(742, 265, 889, 265, sw=2.0)
    mono(c, 816, 258, "valid / ready", size=8)
    # forward from EX's own output register
    wire(c, [(730, 150), (708, 150), (708, 116), (235, 116), (235, 131)], ORANGE, 1.4, "5 3")
    c.text(476, 111, "FWD_EXMEM: the result of the instruction one ahead, from EX's own "
           "output register", 8.6, color=ORANGE)
    # redirect to fetch
    wire(c, [(490, 258), (512, 258), (512, 482)], ORANGE, 1.6)
    mono(c, 520, 478, "ex_redirect_valid_o, ex_redirect_pc_o  →  s1_fetch, s1_id", "start",
         8.6, ORANGE, "bold")
    c.text(520, 492, "once, in the instruction's first clock in EX; never if it has an "
           "exception", 8.4, "start", color=ORANGE)
    # CSR query
    wire(c, [(200, 408), (200, 482)], ORANGE, 1.4, both=True)
    mono(c, 208, 478, "csr_addr_o, csr_re_o, csr_we_o  ▸  s1_csr", "start", 8.6, ORANGE)
    mono(c, 208, 492, "◂  csr_rdata_i, csr_illegal_i   (same clock)", "start", 8.6, ORANGE)
    wire(c, [(310, 370), (359, 370)], P["line"], 1.2)
    c.text(335, 364, "illegal", 7.8, color=P["muted"])
    # fan-in to EX/MEM
    wire(c, [(490, 370), (640, 370), (640, 310), (729, 310)], P["line"], 1.3)
    mono(c, 686, 304, "exc, exccode", size=7.6)
    wire(c, [(310, 394), (345, 394), (345, 422), (700, 422), (700, 350), (729, 350)],
         P["line"], 1.3)
    mono(c, 716, 365, "csr_wdata", "end", size=7.6)
    # md port
    blk(c, 880, 128, 200, 50, "ghost", "md_* : multiplier / divider", "nothing attached")
    note(c, 880, 330, ["EX holds an instruction while", "EX/MEM is full and MEM is not",
                       "ready.  Operand values are", "captured in its first clock,",
                       "because the producers move on."], 8.8)
    return c


# ---------------------------------------------------------------------------
@fig("core-06-mem")
def _():
    c = Canvas(1130, 600)
    title(c, "MEM: checks, the store buffer and the data bus", "rtl/core/s1_mem.sv  ·  a store "
          "is buffered here and only released to memory after it commits in WB")
    tcol = STAGE["M"][3]
    regbar(c, 60, 132, 290, "X", "EX/MEM", "ex_mem_t")
    c.group(130, 86, 770, 430, None, "plain")
    mono(c, 142, 104, "s1_mem", "start", 10.5, tcol, "bold")
    blk(c, 160, 122, 150, 70, "M", "access", ["load, store, LR, SC, AMO", "size, sign, byte window"])
    blk(c, 360, 122, 190, 70, "M", "checks", ["PMA, PMP: asked outside", "alignment; atomics always aligned",
                                              "SC: address before reservation"])
    regbar(c, 650, 132, 100, "M", "MEM/WB", "mem_wb_t")
    blk(c, 690, 122, 180, 110, "M", "complete", ["the instruction waits in", "MEM/WB for its read data,",
                                                 "which is then extended.", "AMO: new = op(old, rs2)",
                                                 "LR: set the reservation"])
    blk(c, 160, 232, 170, 76, "M", "read: store buffer first", ["each byte from its", "youngest older writer"],
        size=9.8)
    blk(c, 380, 232, 170, 76, "M", "read: the bus", ["only beats with a byte", "still missing; two beats",
                                                    "if the access straddles"], size=9.8)
    blk(c, 160, 344, 170, 60, "M", "write: allocate", ["a store-buffer entry,", "not yet committed"],
        size=9.8)
    blk(c, 380, 344, 170, 110, "M", "store buffer", ["a circular queue, in order", "[ committed | uncommitted ]",
                                                    "", "committed entries drain;", "a flush drops the rest"])
    blk(c, 650, 344, 180, 110, "M", "the I2 port", ["one request at a time:", "1  second beat of a read",
                                                   "2  a committed store", "3  a new read"])
    blk(c, 985, 172, 100, 70, "W", "WB", "s1_wb", size=13)

    c.arrow(72, 157, 159, 157, sw=1.6)
    c.arrow(310, 157, 359, 157, sw=1.4)
    c.arrow(550, 150, 649, 150, sw=1.4)
    c.text(600, 144, "fault", 8.2, color=P["muted"])
    wire(c, [(270, 192), (270, 231)], P["line"], 1.3)
    wire(c, [(190, 192), (190, 212), (145, 212), (145, 374), (159, 374)], P["line"], 1.3)
    wire(c, [(300, 232), (300, 212), (600, 212), (600, 180), (649, 180)], GREEN, 1.3)
    c.text(450, 207, "every byte found in the buffer: no bus access", 8.2, color=GREEN)
    c.arrow(330, 270, 379, 270, sw=1.3)
    c.text(355, 264, "rest", 7.8, color=P["muted"])
    wire(c, [(550, 270), (610, 270), (610, 370), (649, 370)], P["line"], 1.3)
    c.arrow(330, 374, 379, 374, sw=1.3)
    c.arrow(550, 410, 649, 410, sw=1.3)
    c.text(600, 404, "drain", 8.2, color=P["muted"])
    wire(c, [(760, 344), (760, 233)], GREEN, 1.4)
    c.text(768, 294, "read data", 8.2, "start", color=GREEN)
    c.arrow(662, 172, 689, 172, sw=1.6)
    c.arrow(870, 207, 984, 207, sw=2.0)
    mono(c, 934, 200, "wb_valid_o", size=8)
    c.text(934, 220, "no ready:", 7.8, color=P["muted"])
    c.text(934, 230, "WB never waits", 7.8, color=P["muted"])
    # ports
    wire(c, [(455, 122), (455, 62)], GREEN, 1.4, both=True)
    mono(c, 463, 60, "chk_* ▸   ◂ pma_i, pma_fault_i, pmp_allow_i", "start", 8.6, GREEN, "bold")
    c.text(463, 73, "one query per access, answered in the same clock", 8.2, "start", color=GREEN)
    wire(c, [(800, 122), (800, 62)], TEAL, 1.3)
    mono(c, 808, 60, "wb_pend_o  ▸  s1_id", "start", 8.6, TEAL, "bold")
    c.text(808, 73, "its rd is not available yet: a user stalls", 8.2, "start", color=TEAL)
    wire(c, [(830, 400), (960, 400)], GREEN, 1.8, both=True)
    mono(c, 968, 397, "dmem_*", "start", 9, GREEN, "bold")
    c.text(968, 409, "I2 MEM-REQ", 8.4, "start", color=GREEN)
    wire(c, [(1050, 242), (1050, 480), (500, 480), (500, 455)], PURPLE, 1.5)
    mono(c, 780, 474, "sb_commit_i", size=8.6, color=PURPLE, weight="bold")
    c.text(780, 494, "a store committed: the oldest uncommitted entry may now drain", 8.4,
           color=PURPLE)
    wire(c, [(420, 540), (420, 455)], RED, 1.4, "5 3")
    mono(c, 428, 538, "flush_i", "start", 8.6, RED, "bold")
    c.text(480, 538, "drops the uncommitted entries and the LR reservation", 8.4, "start", color=RED)
    note(c, 20, 564, [
        "A load of a device register (a region that is not idempotent) is never taken from the "
        "buffer, and waits until it is the oldest instruction in the pipeline.",
        "A FENCE waits in MEM/WB until the store buffer is empty.  A bus error on a draining "
        "store is reported on store_err_o: the store has already retired.",
    ], 9.3, P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-07-wb")
def _():
    c = Canvas(1130, 520)
    title(c, "WB: the commit point", "rtl/core/s1_wb.sv  ·  combinational  ·  the only place "
          "architectural state changes")
    tcol = STAGE["W"][3]
    regbar(c, 60, 132, 250, "M", "MEM/WB", "mem_wb_t")
    c.text(66, 398, "s1_mem's", 8.2, color=P["muted"])
    c.text(66, 409, "register", 8.2, color=P["muted"])
    c.group(130, 86, 560, 320, None, "plain")
    mono(c, 142, 104, "s1_wb", "start", 10.5, tcol, "bold")
    _, fill, stroke, _ = STAGE["W"]
    c.rect(160, 122, 250, 256, fill, stroke, 1.3, 4)
    c.text(285, 142, "what does its arrival do?", 10.5, weight="bold", color=tcol)
    rows = [("1", "an interrupt is pending", "taken instead; nothing commits"),
            ("2", "it carries an exception", "trap; nothing commits"),
            ("3", "MRET", "commit, then resume at mepc"),
            ("4", "FENCE.I", "commit, then refetch what follows"),
            ("5", "anything else", "commit")]
    for i, (n, a, b) in enumerate(rows):
        yy = 170 + i * 42
        c.text(176, yy, n, 10, "start", weight="bold", color=tcol)
        c.text(192, yy, a, 9.8, "start", weight="bold", color=tcol)
        c.text(192, yy + 13, b, 9, "start", color=tcol)
    blk(c, 470, 122, 190, 108, "W", "commit", ["rd ← result  (never x0)", "the CSR write EX computed",
                                               "release the store", "count the instruction"])
    blk(c, 470, 262, 190, 116, "W", "flush and redirect", ["trap:  trap_vec_i", "MRET:  mepc_i",
                                                           "FENCE.I:  next_pc"])
    c.arrow(72, 200, 159, 200, sw=1.6)
    mono(c, 116, 191, "wb_valid", size=7.8)
    c.arrow(410, 176, 469, 176, sw=1.4)
    c.text(440, 170, "3 4 5", 8, color=P["muted"])
    c.arrow(410, 320, 469, 320, sw=1.4)
    c.text(440, 314, "1 2 3 4", 8, color=P["muted"])
    # commit outputs
    outs = [(140, "rf_wr_o", "s1_regfile", "D", PURPLE),
            (170, "csr_commit_o, instret_o", "s1_csr", "periph", PURPLE),
            (200, "sb_commit_o", "s1_mem", "M", PURPLE)]
    for yy, name, dst, st, col in outs:
        c.arrow(660, yy, 879, yy, color=col, sw=1.4)
        mono(c, 770, yy - 5, name, size=8.4, color=col, weight="bold")
        blk(c, 880, yy - 12, 110, 24, st, dst, None, MONO, 9)
    c.arrow(660, 222, 879, 242, color=PURPLE, sw=1.4)
    mono(c, 770, 246, "rvfi_o", size=8.4, color=PURPLE, weight="bold")
    c.text(886, 246, "one record per instruction that", 8.4, "start", color=P["muted"])
    c.text(886, 257, "commits or traps", 8.4, "start", color=P["muted"])
    # trap side
    c.arrow(660, 290, 879, 290, color=PURPLE, sw=1.4, both=True)
    mono(c, 770, 284, "trap_req_o, mret_o ▸", size=8.4, color=PURPLE, weight="bold")
    mono(c, 770, 302, "◂ trap_vec_i, mepc_i", size=8.4, color=PURPLE, weight="bold")
    blk(c, 880, 278, 110, 24, "periph", "s1_csr", None, MONO, 9)
    c.arrow(660, 332, 879, 332, color=RED, sw=1.4, dash="5 3")
    mono(c, 770, 326, "flush_o", size=8.4, color=RED, weight="bold")
    c.text(886, 330, "ID, EX at once;", 8.4, "start", color=RED)
    c.text(886, 341, "MEM a clock later", 8.4, "start", color=RED)
    c.arrow(660, 366, 879, 366, color=PURPLE, sw=1.4)
    mono(c, 770, 360, "redirect_valid_o, _pc_o", size=8.4, color=PURPLE, weight="bold")
    blk(c, 880, 354, 110, 24, "F", "s1_fetch", None, MONO, 9)
    # interrupt in
    wire(c, [(285, 452), (285, 379)], RED, 1.4)
    mono(c, 293, 440, "irq_valid_i, irq_code_i  ◂  s1_csr", "start", 8.6, RED, "bold")
    c.text(293, 453, "already enabled, masked and prioritised", 8.4, "start", color=RED)
    note(c, 20, 484, [
        "An instruction that traps writes nothing: no register, no CSR, and its store is "
        "dropped from the store buffer by the flush.  An interrupt replaces the instruction in "
        "WB,",
        "so mepc is the pc of an instruction that has not executed.  MRET outside machine mode, "
        "SRET and DRET arrive here as exceptions (case 2).",
    ], 9.3, P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-08-csr")
def _():
    c = Canvas(1130, 500)
    title(c, "s1_csr: CSRs, traps and interrupts", "rtl/core/csr/s1_csr.sv  ·  everything "
          "privileged, kept outside the pipeline behind s1_core's ports")
    c.group(270, 76, 600, 360, "", "plain")
    mono(c, 282, 94, "s1_csr", "start", 10.5, weight="bold")
    blk(c, 300, 116, 230, 290, "periph", [], None)
    mono(c, 314, 138, "u_csr_file : s1_csr_file", "start", 9.6, weight="bold")
    note(c, 314, 164, ["88 CSRs, from core_csr.yaml", "",
                       "query (from EX): does it exist,", "is this mode allowed,",
                       "is it read-only?  → value", "",
                       "write (from WB): through", "s1_csr_legalize, WARL fields", "",
                       "mcycle, minstret", "mip: the three interrupt lines"], 9.2, P["ink"])
    blk(c, 620, 116, 220, 130, "periph", [], None)
    mono(c, 634, 138, "u_trap_unit : s1_trap_unit", "start", 9.6, weight="bold")
    note(c, 634, 162, ["trap entry: mepc, mcause,", "mtval, mstatus (MPIE, MPP)",
                       "MRET: restore mstatus", "holds the privilege mode"], 9.2, P["ink"])
    blk(c, 620, 296, 220, 110, "periph", [], None)
    mono(c, 634, 318, "u_irq_prio : s1_irq_prio", "start", 9.6, weight="bold")
    note(c, 634, 342, ["mip & mie, if mstatus.MIE", "(always, below M-mode)",
                       "MEI, then MSI, then MTI"], 9.2, P["ink"])

    c.arrow(620, 160, 531, 160, sw=1.4)
    mono(c, 575, 154, "hw_we/addr/", size=7.4)
    mono(c, 575, 172, "wdata [4]", size=7.4)
    c.arrow(530, 214, 619, 214, sw=1.4)
    mono(c, 575, 208, "mstatus,", size=7.4)
    mono(c, 575, 226, "mepc, mtvec", size=7.4)
    c.arrow(530, 350, 619, 350, sw=1.4)
    mono(c, 575, 344, "mip, mie,", size=7.4)
    mono(c, 575, 362, "mstatus", size=7.4)
    wire(c, [(730, 246), (730, 295)], P["line"], 1.3)
    mono(c, 738, 275, "priv", "start", size=7.8)

    def left(yy, name, into, col, sub=None):
        if into:
            wire(c, [(170, yy), (300, yy)], col, 1.4)
        else:
            wire(c, [(300, yy), (170, yy)], col, 1.4)
        mono(c, 162, yy + 3, name, "end", 8.6, col, "bold")
        if sub:
            c.text(235, yy - 5, sub, 7.8, color=col)

    left(150, "csr_addr_i, csr_we_i", True, ORANGE, "query, EX")
    left(180, "csr_rdata_o, csr_illegal_o", False, ORANGE, "same clock")
    left(240, "csr_commit_i", True, PURPLE, "write, WB")
    left(270, "instret_i", True, PURPLE)
    left(300, "mepc_o", False, PURPLE)
    for i, name in enumerate(("irq_m_ext_i", "irq_m_timer_i", "irq_m_soft_i")):
        left(346 + i * 22, name, True, RED)

    def right(yy, name, into, col, sub=None):
        if into:
            wire(c, [(970, yy), (840, yy)], col, 1.4)
        else:
            wire(c, [(840, yy), (970, yy)], col, 1.4)
        mono(c, 978, yy + 3, name, "start", 8.6, col, "bold")
        if sub:
            c.text(905, yy - 5, sub, 7.8, color=col)

    right(140, "trap_req_i, mret_i", True, PURPLE, "from WB")
    right(170, "trap_vec_o", False, PURPLE, "same clock")
    right(200, "priv_o", False, P["line"])
    right(230, "priv_data_o", False, P["line"], "MPRV applied")
    right(350, "irq_valid_o, irq_code_o", False, RED, "to WB")
    note(c, 20, 466, [
        "A CSR instruction reads in EX and writes in WB.  That is safe only because ID holds it "
        "until everything older has committed.  A trap's four writes (hw_*) and a software write "
        "never arrive together:",
        "an instruction that traps does not commit its CSR write, and an interrupt is taken "
        "instead of a commit.",
    ], 9.3, P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-09-forwarding")
def _():
    c = Canvas(1130, 480)
    title(c, "Where an operand comes from", "decided in ID by s1_hazard, for rs1 and for rs2 "
          "separately: find the youngest older instruction that writes the register")
    X = [150, 390, 630, 870]
    Y, W, H = 150, 150, 80
    for x, st, mod in zip(X, "DXMW", ("s1_id", "s1_execute", "s1_mem", "s1_wb")):
        stage(c, x, Y, W, H, st, mod, reg=(st != "W"))
    for i in range(3):
        c.arrow(X[i] + W, Y + H / 2, X[i + 1] - 1, Y + H / 2, sw=1.8)
    for i, name in enumerate(("ID/EX", "EX/MEM", "MEM/WB")):
        c.text(X[i] + W + 45, Y + H + 14, name, 8.8, weight="bold", color=P["muted"])
    blk(c, X[0], Y + 150, W, 44, "D", "s1_regfile", None, MONO, 9.8)

    # 1  EX/MEM -> EX
    wire(c, [(X[1] + W - 9, Y + 8), (X[1] + W - 9, Y - 28), (X[1] + 40, Y - 28), (X[1] + 40, Y)],
         ORANGE, 1.8)
    c.text(X[1] + 86, Y - 34, "1", 11, weight="bold", color=ORANGE)
    # 2  EX/MEM -> ID
    wire(c, [(X[1] + W - 5, Y + 8), (X[1] + W - 5, Y - 56), (X[0] + 90, Y - 56), (X[0] + 90, Y)],
         ORANGE, 1.8, "6 3")
    c.text(X[0] + 250, Y - 62, "2", 11, weight="bold", color=ORANGE)
    # 3  WB -> regfile -> ID
    wire(c, [(X[3] + 75, Y + H), (X[3] + 75, Y + 172), (X[0] + W, Y + 172)], PURPLE, 1.8)
    wire(c, [(X[0] + 60, Y + 150), (X[0] + 60, Y + H)], PURPLE, 1.8)
    c.text(X[2] + 75, Y + 166, "3", 11, weight="bold", color=PURPLE)
    mono(c, X[2] + 95, Y + 166, "rf_wr", "start", 8.6, PURPLE)
    # no path out of MEM/WB
    c.text(X[2] + W + 45, Y - 10, "no path from here", 8.6, color=GREEN, italic=True)
    c.line(X[2] + W + 37, Y + 2, X[2] + W + 53, Y + 18, GREEN, 2.0)
    c.line(X[2] + W + 53, Y + 2, X[2] + W + 37, Y + 18, GREEN, 2.0)

    ty = Y + 232
    rows = [
        (ORANGE, "1", "the writer is in EX", "the operand is marked FWD_EXMEM.  One clock later "
         "the reader is in EX and takes the value from the EX/MEM register.  No clock lost."),
        (ORANGE, "2", "the writer is in MEM", "its result is already in EX/MEM.  ID copies it "
         "(exmem_i.result) into ID/EX as if it had come from the register file.  No clock lost."),
        (PURPLE, "3", "the writer has committed", "the value is in the register file.  A write "
         "in the same clock as the read is bypassed inside s1_regfile."),
        (GREEN, "✕", "the writer is a load, LR, SC or AMO", "its value does not exist until it "
         "commits, wherever it is: the reader waits in ID.  Load-use costs 2 clocks."),
    ]
    for i, (col, n, a, b) in enumerate(rows):
        yy = ty + i * 21
        c.text(28, yy, n, 11, weight="bold", color=col)
        c.text(44, yy, a, 9.6, "start", weight="bold", color=col)
        c.text(262, yy, b, 9.4, "start", color=P["ink"])
    return c


# ---------------------------------------------------------------------------
@fig("core-10-act4-harness")
def _():
    c = Canvas(1130, 520)
    title(c, "The ACT4 harness", "verif/ACT4/tb/tb_meds_s1_act.sv  ·  the smallest system the "
          "architectural tests need around s1_cpu")
    c.group(40, 70, 1050, 356, "", "plain")
    mono(c, 52, 88, "tb_meds_s1_act", "start", 10.5, weight="bold")
    blk(c, 420, 150, 200, 150, "F", [], None)
    mono(c, 520, 176, "s1_cpu", size=13, color=STAGE["F"][3], weight="bold")
    note(c, 520, 200, ["RESET_PC = 0x8000_0000", "RV64IAC, machine mode"], 9, STAGE["F"][3],
         "middle")
    blk(c, 80, 120, 220, 70, "mem", "RAM model", ["0x8000_0000, 8 MiB", "loaded from the test's ELF"])
    blk(c, 80, 226, 220, 60, "verif", "tohost watcher", ["a store to tohost ends the run:", "1 = pass"])
    blk(c, 80, 320, 220, 70, "verif", "PMA decode", ["what is at this address?", "unmapped → pma_fault_i"])
    blk(c, 760, 110, 150, 60, "fabric", "meds_s1_mem_lite_bridge", ["I2 → AXI4-Lite"], MONO, 8.2)
    blk(c, 950, 110, 120, 60, "periph", "meds_s1_clint", ["0x0200_0000"], MONO, 9)
    blk(c, 760, 214, 310, 70, "verif", "test device  (0x0300_0000)", ["raises and clears the external and",
                                                                     "software interrupt lines"])
    blk(c, 760, 330, 310, 60, "ghost", "+stall", ["random back-pressure on both", "memory ports (make act4 STALL=1)"])

    wire(c, [(420, 170), (300, 170)], BLUE, 1.8, both=True)
    mono(c, 360, 164, "imem_*", size=8.6, color=BLUE, weight="bold")
    wire(c, [(620, 186), (700, 186)], GREEN, 1.8, both=True)
    mono(c, 660, 180, "dmem_*", size=8.6, color=GREEN, weight="bold")
    wire(c, [(722, 140), (760, 140)], GREEN, 1.5, both=True)
    c.arrow(910, 140, 949, 140, color=PURPLE, sw=1.5, both=True)
    wire(c, [(722, 250), (760, 250)], GREEN, 1.5, both=True)
    wire(c, [(711, 120), (711, 96), (190, 96), (190, 120)], GREEN, 1.5, both=True)
    c.text(450, 91, "data accesses to RAM", 8.4, color=GREEN)
    wire(c, [(420, 250), (300, 250)], GREEN, 1.2, "4 3", arrow=True)
    c.text(360, 244, "watches stores", 8, color=P["muted"])
    wire(c, [(470, 300), (470, 350), (300, 350)], GREEN, 1.4, both=True)
    mono(c, 385, 344, "chk_* ▸  ◂ pma_i", size=8.2, color=GREEN)
    # interrupts
    wire(c, [(1010, 170), (1010, 196), (640, 196), (640, 230), (620, 230)], RED, 1.4)
    mono(c, 850, 192, "mtip → irq_m_timer_i  ·  msip → irq_m_soft_i", size=8, color=RED)
    wire(c, [(760, 270), (620, 270)], RED, 1.4)
    mono(c, 690, 290, "irq_m_ext_i", size=8, color=RED)
    mono(c, 690, 301, "(and soft)", size=8, color=RED)
    c.rect(700, 120, 22, 156, "#e9f4ea", GREEN, 1.3, 3)
    c.parts.append(f'<text x="711" y="198" font-family="{SANS}" font-size="8.6" font-weight="bold" '
                   f'fill="#1d4423" text-anchor="middle" transform="rotate(-90 711 201)">'
                   f'address decode</text>')
    note(c, 20, 452, [
        "The framework builds one self-checking ELF per test: the expected values come from the "
        "Sail reference model and are compiled into the program.  The harness only has to load",
        "the ELF, run it and see what it writes to tohost.  scripts/run_act4.py runs all of "
        "them in parallel and writes build/act4/report.md.",
        "Memory map: CLINT 0x0200_0000 (64 KiB)   ·   test device 0x0300_0000 (4 KiB)   ·   "
        "RAM 0x8000_0000 (8 MiB)   ·   everything else: access fault",
    ], 9.3, P["ink"])
    return c


# ===========================================================================
def main():
    ap = argparse.ArgumentParser(description=__doc__.strip().split("\n")[0])
    ap.add_argument("--only", help="draw only the figures whose name contains this")
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    names = [n for n in sorted(FIGS) if not args.only or args.only in n]
    for name in names:
        path = OUT / f"{name}.svg"
        FIGS[name]().save(path)
        print(f"  {path.relative_to(ROOT)}")
    print(f"\n{len(names)} figures written to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
