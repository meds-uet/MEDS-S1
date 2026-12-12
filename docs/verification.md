# How the core is tested

Every pull request has to pass the same five checks before it can be merged. You can run each of
them on your own machine with one command, and `make ci` runs all five in the order CI does.

| # | Command | What it checks | Needs | Time |
|---|---|---|---|---|
| 1 | `make check` | the repository's own rules: every module has a doc page, generated files are up to date, files are where they belong | Python | seconds |
| 2 | `make lint` | the RTL compiles with no warnings | Verilator | seconds |
| 3 | `make lint-style` | a short list of naming rules | Verible | seconds |
| 4 | `make test-unit` | each module against its own testbench | Verilator | a few minutes |
| 5 | `make act4` | the whole core against the RISC-V architectural tests | Verilator (and more, once: see below) | about ten seconds to run |

The first three find mistakes in how the code is *written*. The last two find mistakes in what it
*does*, and they are the ones that matter most.

## Unit tests: one module at a time

Each RTL module has a testbench, `verif/unit/tb_<module>.sv`. It drives the module's inputs and
checks its outputs against expected values, and it is self-checking: it ends with either

```
=== PASS : 369828 checks ===
```

or a failure that says which check, with the expected and the actual value.

```bash
make test-unit                    # all of them
make test-unit TB=tb_s1_fetch     # one
```

A testbench passes only if the simulation ends cleanly **and** that `PASS` line is printed. A
testbench that crashes, hangs or prints nothing does not pass.

Unit tests are where you find out that *your* module is wrong, quickly and with a message that
points at the problem. They do not tell you that the modules work together.

## ACT4: the whole core against the specification

The **RISC-V architectural certification tests** (ACT4) are the official tests of whether a
processor implements the instruction set correctly. They are maintained by RISC-V International,
not by this project, which is the point: they check the core against the specification, not
against our reading of it.

```bash
make act4                         # all 170
make act4 ACT4_FILTER=Zca         # only tests whose name contains "Zca"
make act4 STALL=1                 # the same tests, with memory that randomly makes the core wait
```

### How a test works

1. We give the framework a description of the core: which extensions it has, how its CSRs behave,
   its memory map (`verif/ACT4/config/`).
2. The framework selects the tests that apply and runs each on **Sail**, the formal model of
   RISC-V, to get the right answers.
3. It compiles each test into a program that carries those answers inside it and checks itself as
   it runs.
4. We run each program on the RTL. A program that finds a wrong value reports which one and stops.

So a test does not compare traces and needs no reference simulator at run time. It is a program
that knows what the result of every instruction should be.

### What runs the programs

![The ACT4 harness](figures/core-10-act4-harness.svg)

The harness, `verif/ACT4/tb/tb_meds_s1_act.sv`, is the smallest system the tests need: the core,
a RAM, a CLINT for the timer and software interrupts, and a small test device that can raise an
external interrupt. A program ends by writing to a special address, `tohost`; the harness watches
for that write.

### What is covered

| Suite | Tests | What it exercises |
|---|---:|---|
| `I` | 51 | every RV64I instruction |
| `Zca` | 32 | every compressed instruction |
| `Sm` | 27 | machine-mode CSRs: access rules, read-only fields, write masks, `MRET`, `WFI` |
| `Zaamo` | 18 | the atomic memory operations |
| `Zicclsm` | 16 | misaligned loads and stores |
| `InterruptsSm` | 8 | timer, software and external interrupts, their priority, vectoring |
| `Exceptions` | 7 | illegal instruction, breakpoint, `ECALL`, access faults |
| `Zicsr` | 6 | the six CSR instructions |
| `Zalrsc` | 4 | load-reserved and store-conditional |
| `Zifencei` | 1 | `FENCE.I` |
| | **170** | |

All 170 pass, and pass again with `STALL=1`. The second run matters: with a memory that answers
at once, many of the pipeline's waiting states are never entered. Random delays on both memory
ports are what exercise them.

### When a test fails

```bash
make act4 ACT4_FILTER=Sm_mcsr_access TRACE=1
```

The log (`build/act4/run/<suite>/<test>.log`) says what the test was checking, which register was
wrong and what it should have been, and roughly where in the program. `TRACE=1` adds a file with
one line per committed instruction. [`verif/ACT4/README.md`](../verif/ACT4/README.md) walks
through reading both.

### Why unit tests were not enough

When the five stages were first put together, every unit testbench passed and these tests found
three bugs. None was inside a module. Each was in an assumption one module made about another:

| The tests that failed | What was wrong |
|---|---|
| all 18 `Zaamo` tests, and `SC` | atomics used `rs1 + rs2` as their address. The decoder left the ALU's second input on `rs2`; EX had been simplified to take every address from the ALU |
| 13 trap and interrupt tests | the instruction *after* one that trapped committed once before the handler ran. The flush reaches MEM one clock late, and nothing hid that clock from WB |
| the atomic exception tests | a misaligned `LR`/`SC`/AMO was performed instead of faulting, and an `SC` with no reservation skipped the address checks |

Each fix came with a unit test that would have caught it. That is the pattern to expect: the
architectural tests find the bug, and a unit test keeps it from coming back.

### Building the tests

Running the tests needs only Verilator. *Building* them — the first time, and again whenever the
description of the core changes — needs a RISC-V compiler, the Sail simulator, and two package
managers (`uv`, Ruby's `bundler`). `make act4` does it for you if they are installed, and
`make check-tools` says which are missing. [The ACT4 README](../verif/ACT4/README.md) has the
exact versions and where to get them.

If you only change RTL you may never need to build them: CI does, and caches the result.

## What CI runs

On every pull request (`.github/workflows/pr.yml`):

| Job | Runs |
|---|---|
| repository conventions | `make check` |
| lint | `make lint`, `make lint-style` |
| unit testbenches | `make test-unit` |
| ACT4 architectural tests | `make act4-run`, then again with `STALL=1` |
| **merge gate** | passes only if all four above passed. This is the one check a pull request must have |

Every night, a separate job runs the ACT4 tests from the *newest* version of the upstream test
suite, so that we hear about a new test our core fails before we decide to move to that version.

Pull requests use a **pinned** version of the tests (`verif/ACT4/act4.env`). That keeps a pull
request from failing because of something that changed upstream that day.

## What is not tested yet

It is as important to know this as to know what passes.

| Not done | What it would add |
|---|---|
| **Co-simulation** against a reference simulator | checking *every* committed instruction of a long program, not only the values a test looks at. The testbench exists (`verif/cosim/`) but is not wired up |
| **Random instruction tests** | sequences nobody thought of |
| **Formal verification** | proof, for the properties it covers, instead of examples |
| **Synthesis** | whether the design meets timing, and how big it is |
| **User mode** | the RTL has it behind a parameter; no test runs with it on |

## Writing a test for your own module

The [verification guide](guidelines/VERIFICATION_GUIDE.md) describes what a unit testbench must
contain. The quickest way to start is to copy `verif/unit/tb_s1_alu.sv`: it is short, and it is
the house style.
