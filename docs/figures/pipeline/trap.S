/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * A trap and the return from it.  ECALL traps when it reaches WB; everything
 * younger is flushed and fetch restarts at mtvec.  MRET does the same in the
 * other direction.
 */
#include "demo.h"
DEMO_START
  la   t0, handler
  csrw mtvec, t0
  nop
  nop
demo_begin:
  addi t1, zero, 1
  ecall                   /* traps at WB                                */
  addi t2, zero, 2        /* runs once, after the handler returns       */
  addi t3, zero, 3
demo_end:
  DEMO_FINISH

  .balign 4
handler:
  csrr t4, mepc
  addi t4, t4, 4          /* return to the instruction after the ecall  */
  csrw mepc, t4
  mret
  nop                     /* fetched behind the MRET, never executed    */
  nop
  nop
DEMO_DATA
