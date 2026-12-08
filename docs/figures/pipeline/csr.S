/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * A CSR instruction is serialised: it waits in ID until everything older has
 * retired, because it reads the CSR in EX and writes it in WB.
 */
#include "demo.h"
DEMO_START
demo_begin:
  addi t0, zero, 5
  addi t1, zero, 6
  csrrw t2, mscratch, t0  /* waits for the two instructions above        */
  addi t3, zero, 7
  addi t4, zero, 8
demo_end:
  DEMO_FINISH
DEMO_DATA
