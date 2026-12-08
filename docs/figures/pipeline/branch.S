/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Branches.  Fetch predicts "backward taken, forward not taken" (BTFN).
 * A forward branch that IS taken is a mispredict: the two instructions fetched
 * behind it are squashed.
 */
#include "demo.h"
DEMO_START
  li   t0, 1
demo_begin:
  beq  t0, zero, 1f       /* forward, not taken: predicted correctly    */
  addi t1, zero, 1
  bne  t0, zero, 2f       /* forward, taken: MISPREDICT                 */
  addi t2, zero, 2        /* fetched on the wrong path: squashed        */
  addi t2, zero, 3        /* fetched on the wrong path: squashed        */
1:
  addi t2, zero, 4
2:
  addi t3, zero, 5        /* the branch target                          */
  addi t4, zero, 6
demo_end:
  DEMO_FINISH
DEMO_DATA
