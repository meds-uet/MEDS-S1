/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * A loop.  The backward branch is predicted taken, so the loop body follows
 * with one bubble; only the last iteration, which falls through, mispredicts.
 */
#include "demo.h"
DEMO_START
  li   t0, 2
demo_begin:
1:
  addi t0, t0, -1
  bnez t0, 1b             /* backward: predicted taken                  */
  addi t1, zero, 9        /* after the loop                             */
demo_end:
  DEMO_FINISH
DEMO_DATA
