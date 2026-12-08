# `verif/ACT4/` — Layer 3: architectural certification tests

The RISC-V Architectural Certification Tests (ACT) check that a hart behaves the way the RISC-V
specifications say it must. They are written and maintained by RISC-V International, in
[`riscv/riscv-arch-test`](https://github.com/riscv/riscv-arch-test); this directory is what connects
them to MEDS-S1.

**Every pull request must pass all of them.** They are the functional gate: if your change breaks an
instruction, a trap, a CSR or an interrupt, this is where you find out.

```bash
make act4                        # run all of them (builds the tests first if needed)
make act4 ACT4_FILTER=Sm_        # only tests whose path contains "Sm_"
make act4 STALL=1                # the same tests, with random memory back-pressure
```

```
  Exceptions       7 / 7
  I               51 / 51
  InterruptsSm     8 / 8
  Sm              27 / 27
  Zaamo           18 / 18
  Zalrsc           4 / 4
  Zca             32 / 32
  Zicclsm         16 / 16
  Zicsr            6 / 6
  Zifencei         1 / 1

170/170 passed in 6s   (report: build/act4/report.md, logs: build/act4/run/)
```

## How it works

ACT4, the current framework, does not compare signatures after the run the way the older RISCOF
flow did. It builds **self-checking** programs:

1. The framework reads a description of the hart — which extensions it has, and how it behaves
   wherever the specification leaves a choice — and selects the tests that apply.
2. It runs each test on the **Sail reference model**, configured from the same description, and
   records the results.
3. It compiles those expected results *into* the test. The finished ELF checks itself as it runs
   and reports pass or fail.

So "running ACT4" on MEDS-S1 is simple: load each ELF into the core, let it run, read the verdict.
All the judgement is in step 1 — the description must be true.

```
 verif/ACT4/config/meds-s1-rv64-m/          upstream riscv-arch-test            this repository
 ┌──────────────────────────────┐          (pinned in act4.env)
 │ meds-s1-rv64-m.yaml   (UDB)  │──┐      ┌────────────────────┐
 │ sail.json     (ref. model)   │──┼─────►│ ACT4 framework     │──► 170 self-checking ELFs
 │ rvmodel_macros.h             │──┤      │  + Sail            │         build/act4/elfs/
 │ link.ld                      │──┘      └────────────────────┘                │
 └──────────────────────────────┘                                               ▼
                                                              scripts/run_act4.py
                                                              tb/tb_meds_s1_act.sv  (Verilator)
                                                                                │
                                                                                ▼
                                                                build/act4/report.md
```

## What is here

| Path | What it is |
|---|---|
| `config/meds-s1-rv64-m/` | The description of the hart. Four files; see below. |
| `tb/tb_meds_s1_act.sv` | The harness: `s1_cpu`, the real CLINT behind the real bus bridge, a RAM model, and a watcher for the `tohost` word a test uses to end and to print. |
| `act4.env` | The upstream commit and Sail version the gate runs against. One place; the Makefile and CI both read it. |
| `known_failures.txt` | Tests known to fail, each with a reason. **Empty.** |
| `../../scripts/run_act4.py` | Builds the harness, runs every ELF, writes the report. |
| `../../scripts/elf2hex.py` | Turns an ELF into a memory image. Pure Python, so running tests needs no toolchain. |

### The four configuration files

They are four views of one statement: *this is what the hardware does.*

| File | Read by | Says |
|---|---|---|
| `meds-s1-rv64-m.yaml` | the framework (UDB format) | extensions and parameter values: `RV64IAC_Zicsr_Zifencei`, machine mode, no PMP, misaligned loads and stores supported, what `mtval` holds, which `mtvec` modes exist, … Every line has a note saying where the RTL does it. |
| `sail.json` | the Sail reference model | the same facts in Sail's format, plus the memory map. Its header lists the settings that are MEDS-S1 decisions. |
| `rvmodel_macros.h` | every test | how a test halts, prints, and raises an interrupt *on this harness*. |
| `link.ld` | the linker | where a test is placed: 8 MiB of RAM at `0x8000_0000`. |

The memory map appears in `sail.json`, `link.ld`, `rvmodel_macros.h` and the harness. Keep the four
in step:

| Region | Base | Size | What |
|---|---|---|---|
| CLINT | `0x0200_0000` | 64 KiB | `rtl/peripherals/meds_s1_clint.sv`, through `meds_s1_mem_lite_bridge` |
| test device | `0x0300_0000` | 4 KiB | harness only: drives the external-interrupt line (there is no PLIC yet). Same register layout as Sail's "simple interrupt generator". |
| RAM | `0x8000_0000` | 8 MiB | the test image |
| everything else | | | unmapped: a precise access fault |

## What you need

**To run the tests** (`make act4-run`): Verilator and Python. Nothing else.

**To build the tests** (`make act4-elfs`, which `make act4` does for you the first time, and again
whenever `config/` or `act4.env` changes):

| Tool | Get it | Why |
|---|---|---|
| `riscv64-unknown-elf-gcc` | the prebuilt [riscv-gnu-toolchain release](https://github.com/riscv-collab/riscv-gnu-toolchain/releases) named in `act4.env` (`riscv64-elf-ubuntu-24.04-gcc.tar.xz`); unpack it and put `bin/` on your `PATH`. No compiling. | assembles the tests |
| `sail_riscv_sim` **0.16** | [release tarball](https://github.com/riscv/sail-riscv/releases/tag/0.16); unpack it and put `bin/` on your `PATH` | computes the expected results |
| `uv` | `pip install uv` | runs the framework (it is Python) |
| `bundle` | `sudo apt install ruby ruby-dev build-essential && sudo gem install bundler` | the framework validates the hart description with a Ruby gem |

These are the same versions CI uses (`act4.env`, and the install step of the `act4` job in
`.github/workflows/pr.yml` is a recipe you can copy). `make check-tools` tells you which of them
you have. The framework itself is fetched into
`build/act4/riscv-arch-test`, and its Ruby gems into `build/act4/gems`; nothing is installed outside
`build/`.

**Disk and time.** Building takes two to four minutes and, while it runs, **about 4 GB** of free
disk: the framework generates the tests of every RISC-V extension before it selects ours. That
space is given back as soon as the ELFs are built; what stays in `build/act4` is about 1 GB. Two
builds from the same commit and configuration produce the same programs.

## When a test fails

```bash
make act4 ACT4_FILTER=Sm_mcsr_access TRACE=1
```

1. **Read the log**, `build/act4/run/<suite>/<test>.log`. A failing test prints what it was
   checking, the register that was wrong, and the value it expected:

   ```
   RVCP: Test Info: "test: 553; cg: Sm_mcsr_cg; cp: cp_mcsr_access; bin: medeleg_csrrw1"
   RVCP: Approximate address (failure may be slightly after this): 0x0000000080001104
   RVCP: Register: x13
   RVCP: Bad Value:      0x0000000000000000
   RVCP: Expected Value: 0x00000000000dbbaa
   ```

2. **Read the trace**, `<test>.trace` next to the log (`TRACE=1`): one line per retired
   instruction, with the register and memory it wrote. Find the address from step 1.

3. **Compare with the reference.** Rebuild that suite upstream with `DEBUG=True` to get the
   disassembly and Sail's own instruction trace (the upstream README explains how), and look for the
   first instruction where the two disagree.

4. **Decide which side is wrong.**
   - The RTL does something the specification forbids → fix the RTL.
   - The RTL does something the specification *allows*, but the description says otherwise → fix
     `config/` (both the `.yaml` and `sail.json`), and say why in the commit.
   - Never edit a test, and never add to `known_failures.txt` to get a green tick. An entry there
     needs a reason a reviewer can argue with.

The three bugs ACT4 found while this core was being assembled were all of the first kind, and none
was visible to a unit testbench, because each lay *between* two modules: the decoder and execute
disagreed about how an atomic's address is formed; the core and the memory stage disagreed about
which of them drops a wrong-path instruction after a trap; and the memory stage executed misaligned
atomics that the A extension says must fault.

## When you change what the core implements

Adding an extension, a CSR, or a privilege mode changes the statement in `config/`. In the same
pull request:

1. Update `meds-s1-rv64-m.yaml` **and** `sail.json`. They must agree with each other and with the RTL.
2. `make act4`. The framework now selects more tests; all of them must pass.
3. Update the table in this README and the suite list in `docs/`.

## Moving to a newer test suite

The gate runs a pinned commit so that it is reproducible: the same PR gives the same result
tomorrow. A nightly job runs the suite from upstream's HEAD and reports if it drifts.

To move the pin: change `ACT4_COMMIT` in `act4.env`, run `make act4`, fix what the newer tests find,
and commit both together.

## What does *not* live here

Hand-written ISA tests, and copies of the upstream tests. The tests come from upstream at the pinned
commit; only the description of *our* hart lives in this repository.

## Catalogue projects that land here

M-11 ACT triage · T-07 ACT and co-simulation in CI

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../../docs/guidelines/CODING_STANDARD.md) ·
Verification layers: [`docs/guidelines/VERIFICATION_GUIDE.md`](../../docs/guidelines/VERIFICATION_GUIDE.md) ·
Definition of done: [`PROJECTS.md`](../../PROJECTS.md)*
