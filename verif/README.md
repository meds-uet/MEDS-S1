# `verif/` — Verification

## What lives here
Everything that decides whether the design is correct, in five layers (SPEC §28).

## What does *not* live here
RTL. Testbench-only helper modules go in `verif/common/`.

## How to add something
Find the layer your work belongs to and read that subdirectory's README first.

## What runs today

| Directory | Layer | State |
|---|---|---|
| [`unit/`](unit/README.md) | 1: one module against its testbench | **in the merge gate** — `make test-unit`, 22 testbenches |
| [`ACT4/`](ACT4/README.md) | 3: the core against the RISC-V architectural tests | **in the merge gate** — `make act4`, 170 tests |
| [`cosim/`](cosim/README.md) | 2: every instruction against Spike | written, not wired up (R-05) |
| `formal/`, `conformance/` | formal; MXIF and socket conformance | empty until their projects start |
| [`common/`](common/README.md) | reference models shared by testbenches | in use |

`verilator.vlt` holds every Verilator lint waiver, each with its reason (R-L2).
`verible.rules` is the short rule list of the style lint.

[How the core is tested](../docs/verification.md) is the introduction;
[the verification guide](../docs/guidelines/VERIFICATION_GUIDE.md) is the policy.

## Catalogue projects that land here
all verification projects

---
*Conventions: [`docs/guidelines/CODING_STANDARD.md`](../docs/guidelines/CODING_STANDARD.md) ·
Definition of done: [`PROJECTS.md`](../PROJECTS.md)*
