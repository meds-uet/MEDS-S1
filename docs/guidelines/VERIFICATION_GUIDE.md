# MEDS-S1 Verification Guide

**Status:** Draft for Phase-0 ratification · **Owner:** verification lead

> The verification lead has authority to block merges. If that authority does not exist, the CI gate
> does not exist either — it is a suggestion with a green tick.

---

## 1. The five layers

Each layer catches a different bug class. All five are needed; none substitutes for another.

| Layer | What it checks | Runs | Catches | Owner project | Today |
|---|---|---|---|---|---|
| **0** Lint + elaboration | syntax, latches, width mismatches | every PR | typos, latches | M-10 | **running**: `make lint`, `make lint-style` |
| **1** Unit tests | one module against hand-derived expectations | every PR | logic errors inside a block | M-05, M-06 | **running**: `make test-unit`, 22 testbenches |
| **2** Co-simulation | every retired instruction vs Spike over RVFI | every PR | integration and semantic errors | R-05 | not wired up; the testbench is in `verif/cosim/` |
| **3** ACT4 | compliance with the ratified ISA vs Sail | every PR | spec misreadings, corner cases | M-11, T-07 | **running**: `make act4`, 170 tests |
| **4** Random + coverage | randomly generated sequences, functional coverage | nightly | hazards, timing, the unimagined | T-07 | not started |
| — | **Formal** (orthogonal) | riscv-formal, SVA liveness | nightly | unreachable states, deadlock | R-01, T-07 | not started |

[How the core is tested](../verification.md) describes the layers that run, from a user's side.

**Layer 2 is the backbone and it is built before the datapath exists.** A directed test costs twenty
minutes and covers one case. A co-simulation harness costs three days and covers every case any
program exercises, forever. Teams that skip it spend the three days anyway as one-off debugging and
get no reusable asset for it.

> **Where this project is, honestly.** The core was assembled with layers 0, 1 and 3 and without
> layer 2. Layer 3 found three integration bugs that every unit test had passed
> ([the list](../verification.md#why-unit-tests-were-not-enough)). Architectural tests check the
> values a test looks at; co-simulation checks every instruction. Layer 2 is still the next thing
> to build.

---

## 2. Where your work goes

```
verif/
├── unit/          layer 1 — you are probably here
├── cosim/         layer 2 — Spike comparison over RVFI
├── ACT4/          layer 3 — architectural tests: the core's description, the harness
├── formal/        riscv-formal + SVA properties
├── conformance/   MXIF and socket conformance — reusable, outlive every accelerator
└── common/        reference models and encoders shared by testbenches
```

---

## 3. Writing a unit testbench

Copy [`verif/unit/tb_s1_alu.sv`](../../verif/unit/tb_s1_alu.sv). It is the worked reference and it
demonstrates the three habits below.

### 3.1 Derive expectations from parameters, not constants (R-V2)

```systemverilog
// GOOD — runs unmodified at every XLEN
check("SLL shamt masked", result, 64'd1);
corner[2] = {1'b0, {W-1{1'b1}}};      // INT_MAX, whatever W is

// BAD — silently wrong the moment someone builds a different config
if (result != 64'h7FFFFFFFFFFFFFFF) ...
```

This is what let MEDS-V run the same CSR testbench at VLEN 128, 256 and 512 and watch the check
count rise. A suite written against constants has to be rewritten for the configuration sweep, which
in practice means the sweep does not happen.

### 3.2 Write the golden model from the spec, not from the RTL

If your expected value is a copy of the design's expression, the test proves only that the code
equals itself. Write it from the ISA manual. In `tb_s1_alu.sv` the `golden()` function is
deliberately written in a different style from the DUT.

### 3.3 Test what causes hangs, not only wrong answers (R-V5)

```systemverilog
// If CMP_NONE ever floats, every non-branch instruction becomes a random
// branch. That is a hang, not a wrong answer, and it is far harder to debug.
cmp_op = CMP_NONE; #1;
check1("CMP_NONE is 0", cmp_result, 1'b0);
```

Ready/valid liveness, FIFO full-and-empty, arbiter fairness, and "does this FSM always leave this
state" belong in every testbench that has them.

### 3.4 Report a count and fail loudly (R-V3)

```systemverilog
if (errors == 0) begin
  $display("=== PASS : %0d checks ===", checks);
  $finish;
end else begin
  $display("=== FAIL : %0d errors of %0d checks ===", errors, checks);
  $fatal(1, "tb_<module> failed");
end
```

The runner requires **both** exit code 0 and the `=== PASS` line. A testbench that compiles, runs and
checks nothing exits 0 too — requiring the count is what catches that.

---

## 4. Running things

```bash
make test-unit                     # every unit testbench
make test-unit TB=tb_s1_alu        # just one
python3 scripts/run_unit_tests.py --tb alu --keep    # reuse the build dir while iterating
make act4                          # the architectural tests, on the whole core
make act4 ACT4_FILTER=Zca          # some of them
make act4 STALL=1                  # with random back-pressure from memory
make lint                          # elaboration + lint
make check                         # structure conventions
```

Build artefacts land in `build/unit/<tb_name>/`. Waveforms: add `--trace` to the runner's Verilator
flags locally; **do not** commit VCDs.

---

## 5. Definition of done for a verification task

- ☐ Testbench in `verif/unit/`, named `tb_<module>.sv`
- ☐ Passes, and prints a check count that is plausibly large
- ☐ Expectations derived from parameters (R-V2)
- ☐ At least one hang-class property checked (R-V5)
- ☐ Runs in CI — i.e. it is committed and `make test-unit` finds it
- ☐ Coverage contribution stated in the PR description
- ☐ Module page in `docs/modules/` records the verification status

---

## 6. The architectural tests (ACT4)

Layer 3 runs on every pull request. The practical guide is
[`verif/ACT4/README.md`](../../verif/ACT4/README.md); this section is the policy.

**The tests are not ours.** They come from `riscv/riscv-arch-test`, at the commit pinned in
`verif/ACT4/act4.env`. The expected results come from Sail. What we maintain is the *description of
the core* the framework selects tests from (`verif/ACT4/config/`) and the harness that runs them.

**The description must be true.** Each test checks itself, so there is no partial credit and no
threshold: a test passes or it does not. The one way to cheat is to describe a smaller core than
the one in the RTL, so that the hard tests are never selected. A change to `verif/ACT4/config/` is
therefore reviewed as a change to what the core claims to implement, and must match `misa` and the
[status page](../status.md).

**A failing test is fixed, not listed.** `verif/ACT4/known_failures.txt` exists for the rare case
where the *test* is wrong and an upstream issue is open; every entry names that issue. It is empty,
and a pull request that adds a line to make CI green will be asked for the issue number.

**When you add an extension to the core:**

1. Add it to the description in `verif/ACT4/config/`, in the same pull request as the RTL.
2. `make act4` builds the newly selected tests and runs them.
3. All of them pass, with and without `STALL=1`, before the pull request merges.

**Moving to a newer test suite** is its own pull request: change the commit in `act4.env`, fix or
report what the new tests find. The nightly `act4-latest` job shows in advance what that will be.

---

## 7. Common mistakes

| Mistake | Why it hurts |
|---|---|
| Testbench that only prints, never compares | passes forever, catches nothing |
| Expected values copied from the RTL | proves the code equals itself |
| Hard-coded 64-bit constants | breaks the moment someone builds `s1_nano` |
| `$random` instead of `$urandom` | not reproducible; a failure you cannot re-run is not a bug report |
| Testing only the happy path | the bugs are in backpressure, full FIFOs and reset |
| Waiting for the design to be "ready" | layer 2 is built *before* the datapath, deliberately |
