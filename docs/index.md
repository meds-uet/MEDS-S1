<div class="meds-hero" markdown>

<span class="meds-eyebrow">Maktab-e-Digital Systems · UET Lahore</span>

# MEDS-S1

**An open RISC-V SoC platform for accelerator research.**
Apache-2.0 · [source on GitHub](https://github.com/meds-uet/MEDS-S1)

</div>

MEDS-S1 is a RISC-V system-on-chip that is built to be attached to. The processor in it, the
**S1 core**, is deliberately conventional, so that a student's work can be the accelerator and its
measurement, and not the plumbing around them.

This site documents what is in the repository today.

![The S1 pipeline](figures/core-01-pipeline.svg)

## What works today

The first release is the processor core, tested, with the pieces it needs to take interrupts.

| | |
|---|---|
| **Instruction set** | RV64I, plus A (atomics), C (compressed), Zicsr and Zifencei |
| **Privilege** | machine mode, with precise traps and the machine-mode CSRs |
| **Interrupts** | machine external, timer and software; a CLINT provides the timer and software interrupts |
| **Pipeline** | five stages, in order: IF, ID, EX, MEM, WB |
| **Tested with** | the RISC-V architectural certification tests (ACT4): 170 of 170 pass, on every pull request |

Not in this release: multiply and divide (RV64M), caches, user and supervisor mode, PMP, and the
rest of the SoC around the core. The [status page](status.md) lists exactly what exists, what is
merged but not connected, and what is still a plan.

## Where to start

<div class="grid cards" markdown>

- **I want to understand the processor**

    Start with [the core at a glance](core/index.md). It walks through the five stages with a
    diagram of each, and shows what the pipeline really does, clock by clock, for forwarding,
    branches, loads, traps and interrupts.

- **I want to run it**

    ```bash
    git clone https://github.com/meds-uet/MEDS-S1.git
    cd MEDS-S1
    make check-tools     # what is installed, what is missing
    make test-unit       # every unit testbench
    make act4            # the architectural tests
    ```

    [How the core is tested](verification.md) explains what each of these does and how to read a
    failure.

- **I want to contribute**

    Read [Onboarding](guidelines/ONBOARDING.md) first: it takes you from a fresh clone to a first
    pull request. The [coding standard](guidelines/CODING_STANDARD.md) is short, and CI checks
    most of it for you.

- **I want to look something up**

    Every RTL module has a [reference page](modules/README.md) with its ports, behaviour and test
    status. CSRs are in the [CSR reference](core/csr-reference.md).

</div>

## How this documentation is kept honest

Documentation that describes a design someone hoped to build is worse than none. Three things
keep these pages tied to the hardware:

- **The pipeline charts are measured, not drawn.** Each one is a small program run on the RTL;
  the simulator records where every instruction is on every clock, and the chart is rendered from
  that record. If a change to the RTL moves a cycle, the chart moves, and the build stops if a
  caption is no longer true.
- **The CSR reference is generated** from the same table the CSR hardware is generated from.
- **Every module must have a page**, and CI fails a pull request that adds a module without one.

The target design — the whole platform, including what is not built yet — is described in the
[specification](../specs/MEDS-S1-SPECIFICATION.md). Where the core differs from it today,
[the status page](status.md) says so.
