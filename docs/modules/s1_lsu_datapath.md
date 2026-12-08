# `s1_lsu_datapath`

| | |
|---|---|
| **Status** | WIP — unit-verified; **not instantiated in the core** |
| **Owner** | Ali Hassan (@ali-hassan176) |
| **Backup** | _(assign)_ |
| **Project** | R-02 -- WP6 |
| **Spec** | SPEC sections 11 and 14 |
| **Source** | `rtl/core/s1_lsu_datapath.sv` |
| **Testbench** | `verif/unit/tb_s1_lsu_controller.sv` |

## Purpose

> **Not in the assembled core.** `s1_core`'s load/store path is [`s1_mem`](s1_mem.md). This module is
> merged, linted and unit-tested, but nothing instantiates it. See "Relation to `s1_mem`" below.

The combinational LSU datapath converts a decoded scalar memory operation into byte enables and lane-aligned store data, and converts an XLEN-wide memory response into a sign-extended or zero-extended load result. It also reports supported transfer sizes and natural-alignment validity. The controller owns sequencing; this module owns width and byte-lane transformations.

## Interface contract

| Signal | Dir | Width | Meaning | Contract |
|---|---|---|---|---|
| `addr_i` | in | `3` | byte offset | selects lanes in the XLEN memory beat; the controller retains the full address |
| `store_data_i` | in | `XLEN` | source store value | only the selected transfer width is used |
| `size_i` | in | `ls_size_e` | transfer size | `LS_BYTE`, `LS_HALF`, `LS_WORD`, `LS_DOUBLE` — the type the decoder and every pipeline register use |
| `load_signed_i` | in | 1 | load extension mode | **sign-extend when high**, zero-extend when low: the sense of `decoded_op_t.mem_signed` |
| `response_data_i` | in | `XLEN` | memory response beat | interpreted as little-endian byte lanes |
| `alignment_ok_o` | out | 1 | natural-alignment result | byte always valid; larger transfers require natural alignment |
| `mem_be_o` | out | `XLEN/8` | store byte enables | transfer mask shifted by address lane offset |
| `mem_wdata_o` | out | `XLEN` | replicated store data | selected byte lanes are chosen by `mem_be_o` |
| `load_data_o` | out | `XLEN` | extended load result | valid combinationally from `response_data_i` |

**Latency:** zero cycles; purely combinational.

**Reset state:** none; the module has no clock or reset.

## Parameters

| Parameter | Default | Legal range | Effect |
|---|---|---|---|
| `XLEN` | 64 | 64 for the current platform | operand, response, and output width |

## Behaviour

Natural alignment requirements are:

- byte: any address
- halfword: `addr_i[0] == 0`
- word: `addr_i[1:0] == 0`
- doubleword: `addr_i[2:0] == 0`

Store values are replicated across the XLEN-wide beat at 8, 16, 32, or 64 bits. The controller and downstream memory select the active lanes with `mem_be_o`; this avoids a variable-width barrel shift in the store-data path.

Loads select the requested bytes after shifting the response by the address offset. LB/LH/LW sign-extend (`load_signed_i` high); LBU/LHU/LWU zero-extend. LD returns the selected XLEN-wide value.

## Exceptions and errors

The datapath does not raise architectural exceptions. It reports `alignment_ok_o`; the controller converts a failure into a load or store misaligned fault. There is no invalid size: `ls_size_e` has exactly the four legal values, and rejecting a bad encoding is the decoder's job.

## Verification status

| Layer | Status | Where |
|---|---|---|
| Lint | clean | direct Verilator lint and ModelSim compile |
| Unit test | 177 checks | `verif/unit/tb_s1_lsu_controller.sv` |
| Architectural tests | not covered: it is not in the core | |
| Formal | not yet | |

Coverage includes all load widths, signed/unsigned behavior, negative LH/LW values, dirty upper-bit SB/SH/SW stores, SD, and alignment failures.

## One convention for size and sign

This module used to take a raw 3-bit size and `load_unsigned_i`. The decoder and the pipeline
registers describe the same load as `ls_size_e mem_size` and `mem_signed`. Two modules holding one
fact in opposite senses is a sign-extension bug waiting for the day they are connected, so the
datapath now takes the package's types. If you connect it to `ex_mem_t`, the wires are
`.size_i(ex_mem.mem_size)` and `.load_signed_i(ex_mem.mem_signed)`, with no inverter.

## Relation to `s1_mem`

R-02 produced two load/store designs. `s1_mem` is the one in the pipeline: it issues one access per
cycle, owns a commit-gated store buffer that shares the bus port with loads, splits misaligned
accesses, and implements LR/SC/AMO. `s1_lsu_controller` is a blocking controller for one access at a
time that owns the bus port outright, so it cannot be dropped in.

The reusable half is **`s1_lsu_datapath`**: its lane placement, byte enables and extension were
checked against `s1_mem`'s own lane logic by the `s1_mem` author — no mismatch on 1,540,000 aligned
accesses. What it does not do is an access that crosses an 8-byte beat.

**The open decision** is whether `s1_mem` should instantiate `s1_lsu_datapath` for accesses inside
one beat and keep only the straddling logic for itself, and whether `s1_lsu_controller` then stays
as a simple reference or goes. It is the R-02 owners' and the architect's to make; nothing in this
release depends on it.

## Known limitations

- XLEN=64 is the validated configuration.
- Misaligned accesses are rejected rather than split into multiple transactions.
- PMA, PMP, store-buffer forwarding, and atomics are outside this combinational datapath.

## Open questions

- Whether future cache or store-buffer interfaces need a wider internal lane representation than the current XLEN-wide MEM-REQ payload.
