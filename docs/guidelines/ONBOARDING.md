# Onboarding — from clone to first merged PR

**Target: half a day from clone to a green local build.** If any step takes materially longer, that
is a defect in *our documentation*, not in you — open an issue labelled `type:docs` and we fix it.

---

## Day 1 — get it running

### 1. Tools

You can start with two. The rest are needed for particular jobs, and CI has all of them, so nothing
below the first block stops you from opening a pull request.

**To build, lint and run every unit test:**

| Tool | Why | Check |
|---|---|---|
| `git`, `python3` (≥ 3.10) with PyYAML | everything | `python3 -c "import yaml"` |
| **Verilator 5.020** | simulation and lint. This is the version CI uses, and the one Ubuntu 24.04 installs with `sudo apt install verilator`. Another 5.x usually works, but may warn where CI does not | `verilator --version` |

```bash
git clone https://github.com/meds-uet/MEDS-S1.git
cd MEDS-S1
make check-tools        # what you have, what is missing, and whether versions match CI
make check              # repository conventions
make lint               # the RTL compiles with no warnings
make test-unit          # every unit testbench
```

If `make test-unit` ends with `22/22 passed`, your environment is good.

**For particular jobs:**

| Tool | Needed for | Get it |
|---|---|---|
| RISC-V GCC, Sail, `uv`, Ruby `bundler` | **building** the ACT4 test programs (`make act4` the first time). *Running* them needs only Verilator | exact versions and links: [`verif/ACT4/README.md`](../../verif/ACT4/README.md#what-you-need) |
| **Verible** | `make lint-style`. Skipped locally if absent; CI always runs it | below |
| `mkdocs-material` | `make site`, the documentation website | `pip install -r docs/requirements.txt` |
| `pandoc`, Chrome, `mmdc` | `make docs`, the specification PDF | your package manager; `npm install -g @mermaid-js/mermaid-cli` |
| `spike` | co-simulation, when it is wired up (R-05) | not needed yet |

Verible is one static binary. Use the version in the `Makefile` (`VERIBLE_VERSION`), so that your
result matches CI's:

```bash
V=$(sed -n 's/^VERIBLE_VERSION *?= *//p' Makefile)      # the pinned version
curl -fsSL -o verible.tar.gz \
  "https://github.com/chipsalliance/verible/releases/download/$V/verible-$V-linux-static-x86_64.tar.gz"
mkdir -p ~/verible && tar -xzf verible.tar.gz -C ~/verible --strip-components=1
export PATH=~/verible/bin:$PATH          # add this line to your shell profile
make lint-style
```

### The five checks

Every pull request must pass these. `make ci` runs all five.

| Command | Checks | If it fails |
|---|---|---|
| `make check` | every module has a doc page; generated files are current; files are where they belong | the message names the file and the rule |
| `make lint` | Verilator, `-Wall`: no warnings | fix the RTL. A waiver goes in `verif/verilator.vlt`, with a reason, and is reviewed |
| `make lint-style` | a few naming rules (Verible) | rename; the rule list is `verif/verible.rules` |
| `make test-unit` | each module against its testbench | `make test-unit TB=tb_<module>` to run one |
| `make act4` | the whole core against the RISC-V architectural tests | [How the core is tested](../verification.md) |

### 2. Read, in this order

1. [`README.md`](../../README.md) — what this is
2. [The core at a glance](../core/index.md), then the page of the stage you will work on — how the
   processor that exists today works
3. [Status](../status.md) — what is built, what is not
4. [`specs/SCOPE_CONTRACT.md`](../../specs/SCOPE_CONTRACT.md) §2–3 — what v1.0 is meant to do and **not** do
5. The specification PDF, Part I — the platform and why it exists
6. [`CODING_STANDARD.md`](CODING_STANDARD.md) — §2, §3, §8 at minimum
7. Your own project's page in the Project Catalogue

Then read **one module end to end**: [`rtl/core/s1_alu.sv`](../../rtl/core/s1_alu.sv) and
[`verif/unit/tb_s1_alu.sv`](../../verif/unit/tb_s1_alu.sv). They are the house style. Everything you
write should look like them.

### 3. Find your project

[`PROJECTS.md`](../../PROJECTS.md) maps every catalogue project (M-01 … R-07) to the directories it
touches. Your project page states its objective, deliverables and definition of done.

---

## Day 2 — first change

```bash
git checkout -b m-01/uart-wrapper        # <project-id>/<short-description>
# ... work ...
make check && make lint && make test-unit
make act4                                # if you changed anything under rtl/core/
git commit -m "m-01: add AXI4-Lite UART wrapper

Wraps the OpenTitan UART with the register window of SPEC section 24.

Closes #42"
git push -u origin m-01/uart-wrapper
```

Open a PR against `main`, fill in the template, and link your issue. CI runs in under twenty
minutes; the check that has to be green is **merge gate**. **Nothing merges red**, including work
by the architect.

If CI is red and your machine was green, look at which job failed and run its `make` target: the
output is the same. The usual causes are a different Verilator version (`make check-tools` tells
you) and the style lint, which you may not have installed.

---

## Week 1 — the bridge exercise (recommended)

If you came through `rv-workshop`, do the bridge exercise (project **M-16**): take your own
single-cycle RV32I core, wrap it in the platform's memory interface, and run the platform's RV32I
architectural tests against it.

Most workshop cores fail, informatively. That is the point — it is the fastest way to understand why
the verification harness exists, and it turns one day of workshop into a working mental model of the
whole platform.

---

## The contribution ladder

| Tier | To enter | You do | Reviewed by |
|---|---|---|---|
| **T0** Contributor | `rv-workshop` done | a peripheral via config, a HAL driver, a directed testbench, a benchmark, docs | 1 reviewer |
| **T1** Implementer | 2 merged T0 PRs | one module against a frozen spec | module owner |
| **T2** Owner | 1 T1 module delivered *and verified* | own a module and its spec; review T1 work | tech lead |
| **T3** Architect | — | own an **interface**; only these people may change `specs/INTERFACES.md` | architect + faculty |

Everyone starts at T0, including people who think they shouldn't. The first two tasks are about
learning the harness, not about the difficulty of the code.

---

## Where to ask

| Question | Where |
|---|---|
| "How do I…", "Why is…" | GitHub **Discussions → Q&A** — searchable, unlike chat |
| A design proposal | **Discussions → Design**, before it becomes an issue |
| Something is broken | an issue with `type:bug` |
| Blocked for more than a day | say so in the weekly sync thread — **same day**, not next week |

A blocked contributor who waits a week has lost a sixth of a semester. Raising a blocker early is
the expected behaviour, not an admission of anything.

---

## Getting stuck is normal

The first PR is the hardest because you are learning the harness, the review culture and the domain
at once. Budget two weeks for it. By the third it will take an afternoon.
