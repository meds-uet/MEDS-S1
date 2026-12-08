// Copyright 2026 Maktab-e-Digital Systems Lahore.
// SPDX-License-Identifier: Apache-2.0
//
// rvmodel_macros.h -- how an ACT4 test talks to the MEDS-S1 test harness.
//
// The framework calls these macros at fixed points of every test.  They are
// the only place a test touches anything outside the hart, so they are the
// contract between the tests and verif/ACT4/tb/tb_meds_s1_act.sv.  The addresses
// here must match that testbench and sail.json.
//
//   0x0200_0000  CLINT            rtl/peripherals/meds_s1_clint.sv
//   0x0300_0000  test device      testbench only: drives the external interrupt
//   0x8000_0000  RAM, 8 MiB       holds the test, and `tohost`

#ifndef _RVMODEL_MACROS_H
#define _RVMODEL_MACROS_H

// The hart has the standard machine-mode CSRs, so the default boot code runs.
#define STANDARD_SM_SUPPORTED

// `tohost` is an ordinary word of RAM.  The testbench watches stores to its
// address: that is how a test ends and how it prints.
#define RVMODEL_DATA_SECTION \
        .pushsection .tohost,"aw",@progbits;                \
        .balign 8; .global tohost; tohost: .dword 0;         \
        .balign 8; .global fromhost; fromhost: .dword 0;     \
        .popsection;

##### TERMINATION #####

// Writing 1 to tohost ends the simulation as a pass.
#define RVMODEL_HALT_PASS  \
  li x1, 1                ;\
  la t0, tohost           ;\
  write_tohost_pass:      ;\
    sd x1, 0(t0)          ;\
  self_loop_pass:         ;\
    j self_loop_pass      ;\

// Writing 3 to tohost ends the simulation as a fail.
#define RVMODEL_HALT_FAIL \
  li x1, 3                ;\
  la t0, tohost           ;\
  write_tohost_fail:      ;\
    sd x1, 0(t0)          ;\
  self_loop_fail:         ;\
    j self_loop_fail      ;\

##### CONSOLE #####

// There is no UART in the harness.  A character is printed by storing it to
// tohost with device 1, command 1 in bits 63:48 (the HTIF console convention).
#define RVMODEL_IO_WRITE_STR(_R1, _R2, _R3, _STR_PTR) \
1:                            ;                       \
  lbu  _R1, 0(_STR_PTR)       ;/* Load byte */        \
  beqz _R1, 3f                ;/* Exit if null */     \
  la   _R2, tohost            ;                       \
  li   _R3, 0x0101000000000000;/* device 1, cmd 1 */  \
  or   _R1, _R1, _R3          ;                       \
  sd   _R1, 0(_R2)            ;/* putchar */          \
  addi _STR_PTR, _STR_PTR, 1  ;/* Next char */        \
  j    1b                     ;/* Loop */             \
3:

##### ACCESS FAULTS #####

// Nothing is mapped at address 0: a fetch, load, store or atomic there is a
// precise access fault.
#define RVMODEL_ACCESS_FAULT_ADDRESS 0x00000000

##### TIMER AND SOFTWARE INTERRUPTS (CLINT) #####

#define CLINT_BASE_ADDRESS        0x02000000
#define RVMODEL_MSIP_ADDRESS      (CLINT_BASE_ADDRESS + 0x0000)
#define RVMODEL_MTIMECMP_ADDRESS  (CLINT_BASE_ADDRESS + 0x4000)
#define RVMODEL_MTIME_ADDRESS     (CLINT_BASE_ADDRESS + 0xBFF8)

// mtime advances once per clock in the harness.  The delay must cover the
// code between arming mtimecmp and the instruction under test.
#define RVMODEL_TIMER_INT_SOON_DELAY 2000

// NOPs to wait after raising an interrupt before the test moves on.
#define RVMODEL_INTERRUPT_LATENCY 10

##### EXTERNAL INTERRUPT (test device) #####

// The PLIC is not implemented yet, so the harness carries a small test-only
// device that drives the hart's external-interrupt input.  It has the same
// register layout as the reference model's "simple interrupt generator":
// bit 11 selects MEI, bit 31 says set (1) or clear (0).
#define SIG_PLATFORM_ADDRESS 0x03000004

#define RVMODEL_SET_MEXT_INT(_R1, _R2)                       \
  li _R1, 0x80000800           ; /* set | MEI */             \
  li _R2, SIG_PLATFORM_ADDRESS ;                             \
  sw _R1, 0(_R2)

#define RVMODEL_CLR_MEXT_INT(_R1, _R2)                       \
  li _R1, 0x00000800           ; /* clear | MEI */           \
  li _R2, SIG_PLATFORM_ADDRESS ;                             \
  sw _R1, 0(_R2)

#endif // _RVMODEL_MACROS_H
