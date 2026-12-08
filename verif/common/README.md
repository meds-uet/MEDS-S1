# `verif/common/` — Testbench support code

## What lives here
Code that more than one testbench needs. Today that is reference models: independent descriptions
of what a module should do, written from the ISA manual and not from the RTL.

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
- `s1_instr_enc.svh`: one function per instruction format (`enc_r`, `enc_i`, …), so a testbench
  builds an instruction from its fields and not from a hex constant.
- `s1_mem_golden.svh`: the expectation model of `tb_s1_mem`: when an access is accepted, it works
  out what its completion must look like (fault or data, store-buffer effects, atomics), and the
  testbench compares `s1_mem` against that.
- `s1_mem_model.svh`: the environment of that testbench: the address map and the two
  physical-memory checks, the program-order and physical memory models, and the reporting. A
  D-cache or LSU testbench needs the same environment, which is why it is here.

## Catalogue projects that land here
shared

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
