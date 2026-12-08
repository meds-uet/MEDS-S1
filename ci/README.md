# `ci/` — checksums of the tools CI downloads

CI installs Verilator from Ubuntu's package archive, which verifies it itself.
Three tools come as release tarballs from GitHub, and those are checked against
the hashes here before they are unpacked.

| File | Tool | Version is set in |
|---|---|---|
| `verible.sha256` | Verible (style lint) | `VERIBLE_VERSION` in `Makefile` and `.github/workflows/pr.yml` |
| `sail.sha256` | Sail RISC-V reference model (builds the ACT4 tests) | `SAIL_VERSION` in `verif/ACT4/act4.env` |
| `riscv-gcc.sha256` | RISC-V GNU toolchain, `riscv64-elf-ubuntu-24.04-gcc.tar.xz` (builds the ACT4 tests) | `RISCV_TOOLCHAIN_VERSION` in `verif/ACT4/act4.env` |

GitHub publishes the SHA-256 of every release asset, so a hash can be checked
against the release page (or `gh api repos/<owner>/<repo>/releases/tags/<tag>`)
without trusting the download.

**When you change a version, regenerate its hash in the same commit:**

```bash
curl -fsSL -o verible.tar.gz <the release URL from pr.yml>
sha256sum verible.tar.gz > ci/verible.sha256
```

A version bump without a matching hash fails the CI job at the `sha256sum -c`
step, which is the point.

Not here: scripts, workflow files, or tool binaries.
