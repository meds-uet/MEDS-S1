/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * A machine software interrupt, raised by writing the CLINT's msip register.
 * The interrupt is taken at WB in place of the instruction that is there:
 * that instruction does not execute, and mepc points at it.
 */
#include "demo.h"
DEMO_START
  la   t0, handler
  csrw mtvec, t0
  li   t0, 0x8            /* mie.MSIE                                    */
  csrw mie, t0
  li   t5, 0x02000000     /* CLINT msip                                  */
  li   t6, 1
  csrsi mstatus, 0x8      /* mstatus.MIE: interrupts on                  */
demo_begin:
  sw   t6, 0(t5)          /* raise the software interrupt                */
  addi t1, zero, 1
  addi t1, t1, 1
  addi t1, t1, 1
  addi t1, t1, 1
  addi t1, t1, 1
  addi t1, t1, 1
demo_end:
  DEMO_FINISH

  .balign 4
handler:
  sw   zero, 0(t5)        /* clear msip: the interrupt is a level         */
  mret
  nop                     /* fetched behind the MRET, never executed      */
  nop
  nop
DEMO_DATA
