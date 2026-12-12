# MEDS-S1

**An open RISC-V SoC platform for accelerator research**
Maktab-e-Digital Systems (MEDS), UET Lahore · Apache-2.0

> **Status: the processor core works.** The S1 core — five stages, `RV64IAC_Zicsr_Zifencei`,
> machine mode, with its CSRs, traps and interrupts — passes all 170 applicable RISC-V architectural
> tests (ACT4) on every pull request. The SoC around it (bus, peripherals beyond the CLINT, generator,
> software, boards) is not built yet. **[What exists today →](docs/status.md)**

**Documentation site:** <https://meds-uet.github.io/MEDS-S1/> — the pipeline stage by stage, with
diagrams and with timing charts measured on the RTL.

---

## What this is

MEDS-S1 is a RISC-V system-on-chip platform whose purpose is **to be attached to**. The scalar core
is deliberately conventional; the value is in the frozen attachment interfaces, the SoC generator,
the verification harness, the BSP, and the measurement infrastructure that makes every attached
accelerator's performance claim comparable to every other one's.

It exists to support MS and PhD work in **Edge AI** and **healthcare electronics** — so that a
thesis student's contribution is the accelerator and the measurement, not the plumbing.

| Component | What it is |
|---|---|
| **MEDS-S1** | the platform: SoC, generator, BSP, CI, board ports |
| **S1-Core** | the scalar CPU inside it: RV64IAC today, RV64IMAC when a multiplier is attached |
| **MEDS-V** | the RVV vector coprocessor ([separate repo](https://github.com/meds-uet/MEDS-V)), attached over MXIF |
| **MXIF** | the tightly-coupled extension interface; a profile of OpenHW CV-X-IF |
| **MEDS-X-\<name\>** | any accelerator built for MEDS-S1 |

---

## Quick start

```bash
make check-tools     # what is installed, and what is missing
make check lint      # repository conventions, Verilator lint        (seconds)
make test-unit       # every unit testbench                          (a few minutes)
make act4            # the RISC-V architectural tests on the core
make help            # everything you can do
```

`make ci` runs the whole gate, exactly as CI does: `check`, `lint`, `lint-style`, `test-unit`,
`act4`. Verilator and Python are enough for everything except building the ACT4 test programs
([what that needs](verif/ACT4/README.md#what-you-need)) and the style lint (Verible; skipped
locally if it is not installed, always run in CI).

If a target fails and the message does not tell you how to fix it, that is our bug — open an issue
labelled `type:docs`.

**Want to understand the processor?** → [the core at a glance](docs/core/index.md)

**New contributor?** → [`docs/guidelines/ONBOARDING.md`](docs/guidelines/ONBOARDING.md)
**About to write code?** → [`rtl/core/s1_alu.sv`](rtl/core/s1_alu.sv) and
[`verif/unit/tb_s1_alu.sv`](verif/unit/tb_s1_alu.sv) are the house style; copy their shape

## Repository layout

Every directory has a `README.md` saying what belongs there, what does not, how to add something,
and which catalogue projects land in it. If you are unsure where your code goes, that file answers it.

```
specs/          normative specification — the spec, interfaces, scope contract
rtl/            SystemVerilog: core, cache, fabric, peripherals, socket, common, generated
verif/          unit · ACT4 (architectural tests) · cosim · formal · conformance · common
sw/             bsp · apps · drivers
gen/            SoC generator: configs/*.yaml -> RTL, linker, headers, DTS
configs/        s1_nano · s1_base · s1_ai · s1_linux
boards/         one directory per board, exactly four files each
extensions/     custom ISA extensions + REGISTRY.md (opcode/CSR/accelerator IDs)
docs/           the documentation site: core · modules · guidelines · adr · reviews · figures
scripts/        build, checks, figure and document generation
```

## The document set

Read in this order.

| # | Document | What it answers | Audience |
|---|---|---|---|
| 0 | [docs/status.md](docs/status.md) | **what exists today**, and where it differs from the spec | everyone |
| 0 | [docs/core/](docs/core/index.md) | **how the core works**, stage by stage | anyone reading or changing the RTL |
| 1 | [specs/MEDS-S1-SPECIFICATION.md](specs/MEDS-S1-SPECIFICATION.md) | **the comprehensive spec** of the target platform — architecture, block diagrams, accelerator integration, research methodology | all stakeholders |
| 2 | [specs/INTERFACES.md](specs/INTERFACES.md) | **normative** — MXIF, memory protocol, socket, RVFI, PMAs. The file that must not change. | implementers |
| 3 | [GITHUB_WORKFLOW.md](GITHUB_WORKFLOW.md) | repos, branches, issues, CI, reviews, releases | everyone |
| 4 | [CONTRIBUTING.md](CONTRIBUTING.md) | the short version of 3 and 5 | everyone |
| 5 | [docs/guidelines/](docs/guidelines/) | coding standard, verification guide, review checklist, onboarding | everyone writing code |
| 6 | [docs/adr/](docs/adr/) | why each irreversible decision was made | architects, reviewers |

### The specification as a PDF

[docs/MEDS-S1-Specification.pdf](docs/MEDS-S1-Specification.pdf) — typeset, with
purpose-drawn block, pin-out and timing diagrams plus some rendered flow and state diagrams. This is
the version to circulate for stakeholder review.

```
make docs        # figures + PDF
make figures     # regenerate docs/figures/*.svg only
make check-tools # verify pandoc / chrome / mmdc are present
```

**Every diagram is generated from code**, on top of [scripts/svgkit.py](scripts/svgkit.py), so a
design change is an edit to one file, not a hunt through a drawing tool:
[gen_diagrams.py](scripts/gen_diagrams.py) draws the specification's figures,
[gen_core_figures.py](scripts/gen_core_figures.py) the block diagrams of the core as built, and
[gen_pipeline_charts.py](scripts/gen_pipeline_charts.py) the pipeline timing charts — from traces
the simulator records, not by hand. Needs `python3`, `pandoc`, and Chrome/Chromium; `mmdc` is optional — without
it the mermaid diagrams are skipped and everything else still builds.

---

## Roadmap

| Phase | Deliverable | Exit criterion |
|---|---|---|
| 0 | Specs frozen, CI green on an empty core | design review passed |
| 1 | S1-Core, CSR/traps, completion buffer, RVFI, co-simulation | RV64I arch-tests green vs Sail |
| 2 | Fabric, peripherals, generator, BSP, Verilator board | "Hello World" from C |
| 3 | Debug Module, DDR, caches, KC705 | **load and debug any ELF over JTAG, no resynthesis** |
| 4 | Accelerator socket, conformance TBs, MEDS-V adapter | **two accelerators attached by two people who did not write the core** |
| 5 | S-mode, Sv39, OpenSBI, Buildroot | shell prompt on the board |

**Where we are:** Phase 1's exit criterion is met for RV64IAC in machine mode — the architectural
tests are green against Sail. The core commits in order, without a completion buffer
([ADR-0004](docs/adr/0004-in-order-completion.md), proposed); co-simulation and RV64M are the open
parts of Phase 1.

Phase 3 is what unlocks the rest of the lab. Phase 4 is what proves this is a platform rather than a
processor.

---

## Related MEDS projects

| Repo | Relationship |
|---|---|
| [`RVV`](https://github.com/meds-uet/MEDS-V) — MEDS-V | the vector coprocessor; MEDS-S1's first client.  |

---

**The CI gate is real and it applies to everyone:** the *merge gate* check must be green, and
nothing merges red. It is `make ci`: the same five targets on your machine and in CI.

---

*Copyright © 2026 Maktab-e-Digital Systems Lahore. Licensed under the Apache License, Version 2.0.*
