# `verif/common/` — Testbench support code

## What lives here
Clock and reset generators, scoreboards, AXI bus-functional models, coverage helpers.

## What does *not* live here
Anything synthesisable.

## How to add something
If two testbenches need it, it belongs here.

## Contents
- `rvc_golden.svh`: reference model for RV64C expansion, written from the ISA manual
  independently of the RTL. Used by `tb_s1_rvc_expand`.
- `btfn_golden.svh`: reference model for static BTFN prediction.
- `rv64_golden.svh`: reference RV64IMAC_Zicsr_Zifencei decoder (mask/match table) producing
  `decoded_op_t`, plus a generator of legal encodings. Used by `tb_s1_execute`.

## Catalogue projects that land here
shared

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
