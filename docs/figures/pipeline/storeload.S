/* Copyright 2026 Maktab-e-Digital Systems Lahore.
 * SPDX-License-Identifier: Apache-2.0
 *
 * A store followed by a load of the same address.  The store waits in the
 * store buffer until it commits; the load takes its data from the buffer
 * instead of from memory.
 */
#include "demo.h"
DEMO_START
  li   t0, 0x55
demo_begin:
  sd   t0, 8(a0)          /* enters the store buffer in MEM             */
  ld   t1, 8(a0)          /* forwarded from the store buffer            */
  addi t2, t1, 1          /* load-use                                   */
demo_end:
  DEMO_FINISH
DEMO_DATA
