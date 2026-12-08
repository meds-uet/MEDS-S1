# Copyright 2026 Maktab-e-Digital Systems Lahore.
# SPDX-License-Identifier: Apache-2.0
#
# MEDS-S1 top-level Makefile -- the single entry point for everything.
#
#   make help                 what you can do
#   make check-tools          what you are missing
#   make ci                   everything the PR gate runs, in the same order
#
# The gate is five steps.  Each is a target you can run on its own:
#
#   make check                repository conventions (seconds)
#   make lint                 Verilator: does it elaborate, is it clean
#   make lint-style           Verible: a short list of naming and coding rules
#   make test-unit            every unit testbench
#   make act4                 the RISC-V architectural certification tests
#
# Targets that are not built yet exist and name the project that owns them, so
# enabling one in CI is a one-line change rather than a new pipeline.

PY      ?= python3
CONFIG  ?= s1_base
BOARD   ?= verilator
TB      ?=
SCRIPTS := scripts
DOCS    := docs
FIGS    := $(DOCS)/figures
PDF     := $(DOCS)/MEDS-S1-Specification.pdf
SPEC    := specs/MEDS-S1-SPECIFICATION.md
BUILD   := build

# Tool versions the CI gate uses.  A different local version is a warning, not
# an error -- but if CI disagrees with your machine, this is the first thing to
# check (make check-tools).
VERILATOR_VERSION ?= 5.020
VERIBLE_VERSION   ?= v0.0-4250-gc1fe2daf

# Packages must be compiled before anything that imports them.
RTL_PKGS  := $(shell find rtl -name '*_pkg.sv' 2>/dev/null | sort)
RTL_MODS  := $(shell find rtl -name '*.sv' ! -name '*_pkg.sv' 2>/dev/null | sort)
RTL_SRCS  := $(RTL_PKGS) $(RTL_MODS)
CFG_FILE  := configs/$(CONFIG).yaml

# ACT4: the pinned test-suite commit and reference-model version live in one
# file, shared with the CI workflow.
include verif/ACT4/act4.env
ACT4_CONFIG ?= meds-s1-rv64-m
ACT4_DIR    := $(BUILD)/act4
ACT4_SRC    := $(ACT4_DIR)/riscv-arch-test
ACT4_ELFS   := $(ACT4_DIR)/elfs
ACT4_CFGDIR := verif/ACT4/config/$(ACT4_CONFIG)
ACT4_STAMP  := $(ACT4_ELFS)/.built-$(ACT4_CONFIG)-$(ACT4_COMMIT)
JOBS        ?= $(shell nproc 2>/dev/null || echo 4)

export PUPPETEER_EXECUTABLE_PATH ?= $(shell command -v google-chrome || command -v chromium || command -v chromium-browser)

.DEFAULT_GOAL := help

# =============================================================================
# Help
# =============================================================================
.PHONY: help
help:
	@echo "MEDS-S1 -- make targets"
	@echo
	@echo "  The PR gate (make ci runs all five)"
	@echo "    check          repository conventions: structure, docs, generated files"
	@echo "    lint           Verilator lint and elaboration"
	@echo "    lint-style     Verible style lint on rtl/ (needs verible)"
	@echo "    test-unit      unit testbenches            [TB=<name> for one]"
	@echo "    act4           architectural certification tests on the core"
	@echo "                   [ACT4_FILTER=<text> for some]  [STALL=1 adds memory back-pressure]"
	@echo
	@echo "  Everyday"
	@echo "    check-tools    what is installed, and whether versions match CI"
	@echo "    csr-gen        regenerate the CSR package and its reference page from core_csr.yaml"
	@echo "    act4-elfs      (re)build the ACT4 test ELFs for $(ACT4_CONFIG)"
	@echo "    act4-run       run the ELFs already in build/act4/elfs, no rebuild"
	@echo "    format         run the Verible formatter on FILES=\"a.sv b.sv\" (optional)"
	@echo "    hooks          install the git pre-commit hook (optional, once per clone)"
	@echo
	@echo "  Documentation"
	@echo "    docs           figures + specification PDF"
	@echo "    figures        regenerate docs/figures/*.svg"
	@echo "    site           build the documentation site into build/site (needs mkdocs)"
	@echo "    site-serve     preview the site at http://127.0.0.1:8000 while you edit"
	@echo "    pipeline-traces  re-run the pipeline demos on the RTL (then: make figures)"
	@echo "    catalogue      rebuild the project catalogue PDF"
	@echo "    projects       regenerate PROJECTS.md from the catalogue"
	@echo
	@echo "  Not implemented yet -- each names its owning project"
	@echo "    gen            SoC generator            (R-04)"
	@echo "    sw             build the BSP and apps   (T-06)"
	@echo "    run            run PROG on BOARD        (T-06 / R-06)"
	@echo "    cosim          Spike co-simulation      (R-05)"
	@echo "    bench          benchmark suite          (M-07 / M-08)"
	@echo "    formal         riscv-formal             (R-01 / T-07)"
	@echo "    synth          FPGA synthesis           (T-08)"
	@echo
	@echo "  Variables: CONFIG=$(CONFIG)  BOARD=$(BOARD)  ACT4_CONFIG=$(ACT4_CONFIG)"
	@echo "  Configs:   $(patsubst configs/%.yaml,%,$(wildcard configs/*.yaml))"

# =============================================================================
# Environment
# =============================================================================
.PHONY: check-tools
check-tools:
	@ok=1; \
	need() { printf "  %-28s " "$$1"; \
	         if command -v $$1 >/dev/null 2>&1; then echo "OK"; \
	         else echo "MISSING -- $$2"; ok=0; fi; }; \
	opt()  { printf "  %-28s " "$$1"; \
	         if command -v $$1 >/dev/null 2>&1; then echo "OK"; \
	         else echo "absent -- $$2"; fi; }; \
	ver()  { printf "  %-28s " "$$1 version"; \
	         if [ "$$2" = "$$3" ]; then echo "OK ($$2)"; \
	         else echo "$$2 -- CI uses $$3; results can differ"; fi; }; \
	echo "Required:"; \
	need $(PY)                     "everything"; \
	need verilator                 "simulation and lint"; \
	if command -v verilator >/dev/null 2>&1; then \
	  ver verilator "$$(verilator --version | awk '{print $$2}')" "$(VERILATOR_VERSION)"; \
	fi; \
	echo "Style lint (make lint-style; CI always runs it):"; \
	opt verible-verilog-lint       "see docs/guidelines/ONBOARDING.md"; \
	if command -v verible-verilog-lint >/dev/null 2>&1; then \
	  ver verible "$$(verible-verilog-lint --version | head -n 1 | awk '{print $$2}')" "$(VERIBLE_VERSION)"; \
	fi; \
	echo "ACT4 (make act4):"; \
	opt riscv64-unknown-elf-gcc    "building the test ELFs"; \
	opt sail_riscv_sim             "reference model, version $(SAIL_VERSION)"; \
	opt uv                         "runs the ACT4 framework"; \
	opt bundle                     "Ruby bundler, for the framework's UDB gem"; \
	echo "Other verification (R-05):"; \
	opt spike                      "co-simulation reference"; \
	echo "Git hooks (optional):"; \
	opt pre-commit                 "pip install pre-commit, then: make hooks"; \
	echo "Documentation:"; \
	opt pandoc                     "specification PDF"; \
	opt google-chrome              "PDF rendering"; \
	opt mmdc                       "mermaid diagrams (optional)"; \
	echo; \
	[ $$ok -eq 1 ] && echo "required toolchain OK" || \
	  { echo "missing required tools -- see docs/guidelines/ONBOARDING.md"; exit 1; }

# =============================================================================
# Conventions
# =============================================================================
.PHONY: check check-structure check-docs check-projects check-csr-gen
check: check-structure check-docs check-projects check-csr-gen

check-projects:
	@$(PY) $(SCRIPTS)/gen_projects_index.py --check

check-structure:
	@$(PY) $(SCRIPTS)/check_structure.py

check-docs:
	@$(PY) $(SCRIPTS)/check_docs.py

# The checked-in CSR package must match a fresh run of its generator.
check-csr-gen:
	@$(PY) gen/s1_csr_gen.py --check
	@$(PY) $(SCRIPTS)/gen_csr_reference.py --check

.PHONY: csr-gen
csr-gen:
	@$(PY) gen/s1_csr_gen.py
	@$(PY) $(SCRIPTS)/gen_csr_reference.py

# =============================================================================
# Lint
#
# Two tools, two jobs, both small:
#
#   lint        Verilator.  Does the design elaborate, and is it free of the
#               things that become bugs: width mismatches, latches, undriven or
#               unused signals, missing pins.  Waivers: verif/verilator.vlt.
#   lint-style  Verible, on rtl/ only, with the short rule list in
#               verif/verible.rules.  Testbenches are not style-linted.
#
# Formatting is not checked anywhere.  `make format` is there if you want it.
# =============================================================================
.PHONY: lint
lint: $(CFG_FILE)
	@echo "lint + elaborate: CONFIG=$(CONFIG)"
	@verilator --lint-only -Wall --timing \
	  $(addprefix -I,$(sort $(dir $(RTL_SRCS)))) \
	  verif/verilator.vlt $(RTL_SRCS) \
	  && echo "  lint clean"

.PHONY: lint-style
lint-style:
	@if command -v verible-verilog-lint >/dev/null 2>&1; then \
	   echo "style lint: $(words $(RTL_SRCS)) RTL files"; \
	   verible-verilog-lint --rules_config verif/verible.rules $(RTL_SRCS) \
	     && echo "  style lint clean"; \
	 elif [ -n "$(REQUIRE_VERIBLE)" ]; then \
	   echo "lint-style: verible-verilog-lint is not installed"; exit 1; \
	 else \
	   echo "style lint: skipped -- verible-verilog-lint is not installed."; \
	   echo "  CI runs this check on every PR.  To run it yourself, install Verible"; \
	   echo "  $(VERIBLE_VERSION): docs/guidelines/ONBOARDING.md."; \
	 fi

# Optional.  The formatter does not reproduce the house style exactly (compare
# its output on rtl/core/s1_alu.sv), so it is never run on the whole tree and
# never checked.  Use it on your own new file if it helps, then read the diff.
.PHONY: format
format:
	@[ -n "$(FILES)" ] || { echo "usage: make format FILES=\"rtl/core/my_module.sv ...\""; exit 2; }
	@verible-verilog-format --flagfile=.verible-format.flags --inplace $(FILES)
	@echo "formatted: $(FILES)"

.PHONY: hooks
hooks:
	@command -v pre-commit >/dev/null 2>&1 \
	  || { echo "pre-commit not found. Run: pip install pre-commit"; exit 1; }
	@pre-commit install
	@echo "pre-commit hook installed"

# =============================================================================
# Unit tests
# =============================================================================
.PHONY: test-unit test
test-unit:
	@$(PY) $(SCRIPTS)/run_unit_tests.py $(if $(TB),--tb $(TB),) --jobs $(JOBS)

test: test-unit

# =============================================================================
# ACT4 -- the RISC-V architectural certification tests
#
#   make act4                       run every test (builds the ELFs first if needed)
#   make act4 ACT4_FILTER=Sm_       only tests whose path contains "Sm_"
#   make act4 STALL=1               the same tests with random memory back-pressure
#   make act4-elfs                  only (re)build the ELFs
#
# The ELFs are built by the upstream framework from verif/ACT4/config/, at the
# commit pinned in verif/ACT4/act4.env.  They are rebuilt when that commit or
# the configuration changes.  Building needs riscv64-unknown-elf-gcc,
# sail_riscv_sim, uv and Ruby's bundler; running them needs only Verilator.
# See verif/ACT4/README.md.
# =============================================================================
.PHONY: act4 act4-run act4-elfs act4-clean
act4: $(ACT4_STAMP)
	@$(MAKE) --no-print-directory act4-run

# Run whatever ELFs are in build/act4/elfs, without checking that they are up
# to date.  CI uses this after restoring the ELFs from its cache, where the
# cache key (pinned commit + configuration) is what guarantees they are.
act4-run:
	@$(PY) $(SCRIPTS)/run_act4.py --elfs $(ACT4_ELFS) --jobs $(JOBS) \
	  $(if $(ACT4_FILTER),--filter $(ACT4_FILTER),) $(if $(STALL),--stall,) \
	  $(if $(SEED),--seed $(SEED),) $(if $(TRACE),--trace,)

act4-elfs: $(ACT4_STAMP)

# The framework at the pinned commit.  A shallow fetch of exactly that commit
# (about 40 MB), tried three times because a dropped connection is common.
$(ACT4_SRC)/.fetched-$(ACT4_COMMIT):
	@echo "act4: fetching riscv-arch-test at $(ACT4_COMMIT)"
	@rm -rf $(ACT4_SRC) && mkdir -p $(ACT4_SRC)
	@git -C $(ACT4_SRC) init -q
	@git -C $(ACT4_SRC) remote add origin $(ACT4_REPO)
	@for try in 1 2 3; do \
	   git -C $(ACT4_SRC) fetch -q --depth 1 origin $(ACT4_COMMIT) && break; \
	   [ $$try -lt 3 ] || { echo "act4: could not fetch $(ACT4_REPO)"; exit 1; }; \
	   echo "act4: fetch failed, retrying ($$try of 3)"; sleep 5; \
	 done
	@git -C $(ACT4_SRC) checkout -q FETCH_HEAD
	@touch $@

# BUNDLE_PATH keeps the framework's Ruby gems inside build/, not in your own
# Ruby installation.
$(ACT4_STAMP): $(ACT4_SRC)/.fetched-$(ACT4_COMMIT) $(wildcard $(ACT4_CFGDIR)/*)
	@for t in riscv64-unknown-elf-gcc sail_riscv_sim uv bundle; do \
	   command -v $$t >/dev/null 2>&1 || { \
	     echo "act4: '$$t' is needed to build the test ELFs and is not on PATH."; \
	     echo "  See verif/ACT4/README.md, section 'What you need'."; exit 1; }; \
	 done
	@echo "act4: building test ELFs for $(ACT4_CONFIG) (about a minute)"
	@rm -rf $(ACT4_ELFS)
	@BUNDLE_PATH=$(abspath $(ACT4_DIR))/gems \
	 $(MAKE) --no-print-directory -C $(ACT4_SRC) \
	   CONFIG_FILES=$(abspath $(ACT4_CFGDIR))/test_config.yaml \
	   WORKDIR=$(abspath $(ACT4_DIR))/work JOBS=$(JOBS) CLEAN_INTERMEDIATES=True
	@mkdir -p $(ACT4_ELFS)
	@cp -r $(ACT4_DIR)/work/$(ACT4_CONFIG)/elfs/. $(ACT4_ELFS)/
	@cp $(ACT4_DIR)/work/$(ACT4_CONFIG)/test_list.md $(ACT4_ELFS)/
	@# The framework generates the tests of every extension before it selects
	@# ours: about 4 GB.  Only the ELFs above are needed from here on, so give
	@# the space back.  `clean -X` removes ignored (generated) files only.
	@git -C $(ACT4_SRC) clean -qfdX tests
	@rm -rf $(ACT4_DIR)/work
	@touch $@
	@echo "act4: $$(find $(ACT4_ELFS) -name '*.elf' | wc -l) test ELFs in $(ACT4_ELFS)"

act4-clean:
	@rm -rf $(ACT4_DIR)
	@echo "cleaned $(ACT4_DIR)"

# =============================================================================
# The whole gate, in the order CI runs it: cheapest first.
# =============================================================================
.PHONY: ci
ci: check lint lint-style test-unit act4
	@echo
	@echo "PR gate passed."

# =============================================================================
# Documentation
# =============================================================================
.PHONY: docs figures pdf html catalogue
docs: figures pdf

figures:
	@$(PY) $(SCRIPTS)/gen_diagrams.py
	@$(PY) $(SCRIPTS)/gen_core_figures.py
	@$(PY) $(SCRIPTS)/gen_pipeline_charts.py

# The documentation site: docs/ as web pages (mkdocs.yml).  CI builds it on
# every pull request and publishes it from main (.github/workflows/pages.yml).
.PHONY: site site-serve
site:
	@command -v mkdocs >/dev/null 2>&1 \
	  || { echo "mkdocs not found. Run: pip install -r docs/requirements.txt"; exit 1; }
	@mkdocs build
	@echo "site: build/site/index.html"

site-serve:
	@mkdocs serve

# Re-run the pipeline demo programs on the RTL (docs/figures/pipeline/*.S) and
# record the traces the pipeline charts are drawn from.  Needed only after an
# RTL change that alters pipeline timing; `make figures` then redraws.
.PHONY: pipeline-traces
pipeline-traces:
	@$(PY) $(SCRIPTS)/gen_pipeline_traces.py

pdf: $(PDF)

$(PDF): $(SPEC) $(SCRIPTS)/build_pdf.py $(wildcard $(FIGS)/*.svg)
	@$(PY) $(SCRIPTS)/build_pdf.py

html:
	@$(PY) $(SCRIPTS)/build_pdf.py --gen --keep-html

catalogue:
	@$(PY) $(SCRIPTS)/gen_project_catalogue.py

.PHONY: projects
projects:
	@$(PY) $(SCRIPTS)/gen_projects_index.py

# =============================================================================
# Growth slots.  Each fails with the project that owns it, so nobody wastes an
# afternoon discovering the target is a stub.
# =============================================================================
define NOT_YET
	@echo "make $(1): not implemented yet."; \
	 echo "  Owner project: $(2)"; \
	 echo "  See: $(3)"; \
	 exit 2
endef

.PHONY: gen sw run cosim bench formal synth coverage test-random bench-compare
gen:
	$(call NOT_YET,gen,R-04 (SoC generator),gen/README.md and SPEC section 26)

sw:
	$(call NOT_YET,sw,T-06 (board support package),sw/README.md)

run:
	$(call NOT_YET,run,T-06 / R-06 (BSP and debug module),SPEC section 27.1)

cosim:
	$(call NOT_YET,cosim,R-05 (RVFI + Spike co-simulation),verif/cosim/README.md)

bench:
	$(call NOT_YET,bench,M-07 / M-08 (benchmark suites),sw/apps/README.md)

bench-compare:
	$(call NOT_YET,bench-compare,M-07 (benchmark harness),SPEC NFR-10)

formal:
	$(call NOT_YET,formal,R-01 / T-07 (formal verification),verif/formal/README.md)

coverage:
	$(call NOT_YET,coverage,T-07 (functional coverage),verif/README.md)

test-random:
	$(call NOT_YET,test-random,T-07 (constrained random),verif/README.md)

synth:
	$(call NOT_YET,synth,T-08 (KC705 port),boards/kc705/README.md)

# =============================================================================
.PHONY: clean distclean
clean:
	@rm -rf $(BUILD)
	@echo "cleaned build/"

distclean: clean
	@rm -f $(PDF) $(DOCS)/MEDS-S1-Specification.html
	@rm -rf $(FIGS) $(SCRIPTS)/__pycache__
	@echo "cleaned generated documentation"
