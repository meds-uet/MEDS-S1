/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Load-use: an instruction that needs a loaded value has to wait for it.
 */
#include "demo.h"
DEMO_START
demo_begin:
  ld   t0, 0(a0)          /* the value exists only after MEM           */
  addi t1, t0, 1          /* needs t0: must wait                       */
  addi t2, t1, 1          /* runs behind it                            */
  addi t3, zero, 7        /* independent, still queued behind          */
demo_end:
  DEMO_FINISH
DEMO_DATA
