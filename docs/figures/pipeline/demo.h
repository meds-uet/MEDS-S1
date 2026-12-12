/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Shared by the pipeline demo programs: start-up and the way a demo ends.
 */

/* Uncompressed code only, so every instruction is 4 bytes and the pc column of
 * a chart is easy to read. */
.option norvc

/* Start: a few NOPs so the pipeline is in steady state before demo_begin. */
.macro DEMO_START
  .section .text
  .globl _start
_start:
  la   sp, stack_top
  la   a0, scratch            /* a0 = address of a scratch doubleword */
  nop
  nop
  nop
.endm

/* End: storing 1 to `tohost` stops the simulation as a pass. */
.macro DEMO_FINISH
  li   t0, 1
  la   t1, tohost
  sd   t0, 0(t1)
1:
  j    1b
.endm

/* Data every demo has. */
.macro DEMO_DATA
  .section .data
  .balign 8
  .globl tohost
tohost:  .dword 0
scratch: .dword 0x1122334455667788
         .dword 0
  .balign 16
  .space 256
stack_top:
.endm
