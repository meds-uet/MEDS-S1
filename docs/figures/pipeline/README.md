# `docs/figures/pipeline/` — where the pipeline charts come from

The pipeline charts in the documentation (`core-2x-*.svg`) are not drawn by hand. Each one is a
small assembly program here, run on the real RTL, with the simulator recording which instruction
was in which pipeline register on every clock.

| File | What it is |
|---|---|
| `<name>.S` | the demo program. The chart covers the instructions between `demo_begin` and `demo_end` |
| `demo.h`, `demo.ld` | the few lines every demo shares: how it ends, and where it is linked |
| `<name>.dis` | its disassembly — **generated, committed** |
| `<name>.pipe` | the per-clock trace from the simulator — **generated, committed** |

The two generated files are committed so that drawing the figures (`make figures`) needs only
Python. Re-creating them needs the RISC-V compiler and Verilator:

```bash
make pipeline-traces      # .S  ->  .dis + .pipe     (after an RTL change that alters timing)
make figures              # .pipe -> docs/figures/core-2x-*.svg
```

If you change the pipeline's timing, run both and look at the diff of the charts: it shows exactly
which cycle moved.

To add a chart: write `<name>.S` following an existing one, add it to `CHARTS` in
`scripts/gen_pipeline_charts.py`, and run the two commands.
