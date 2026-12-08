/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Forwarding: each instruction uses the result of the one before it, and
 * nothing stalls.
 */
#include "demo.h"
DEMO_START
demo_begin:
  addi t0, zero, 5        /* t0 = 5                                   */
  addi t1, t0, 1          /* needs t0: still in EX       -> forward   */
  add  t2, t1, t0         /* needs t1 (EX) and t0 (EX/MEM) -> forward */
  sub  t3, t2, t1         /* needs t2 (EX) and t1 (EX/MEM) -> forward */
  xor  t4, t3, t0         /* t0 is in the register file by now        */
demo_end:
  DEMO_FINISH
DEMO_DATA
