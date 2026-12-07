/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "asm_support_loongarch64.S"

// Native-ABI wrapper for ExecuteSwitchImpl. a0 is the execution context,
// a1 the selected implementation and a2 the dex-PC address. Preserve the
// dex PC in a callee-saved register so unwinders can identify interpreter
// frames; r21 is deliberately never used.
ENTRY ExecuteSwitchImplAsm
  INCREASE_FRAME 16
  SAVE_GPR_CFI $s7, 30, 0
  SAVE_GPR_CFI $ra, 1, 8
  or $s7, $a2, $zero
  CFI_DEFINE_DEX_PC_WITH_OFFSET(4 /* a0 */, 30 /* s7 */, 0)
  jirl $ra, $a1, 0
  RESTORE_GPR_CFI $s7, 30, 0
  RESTORE_GPR_CFI $ra, 1, 8
  DECREASE_FRAME 16
  jirl $zero, $ra, 0
END ExecuteSwitchImplAsm

// Resolve a JNI native method while preserving its complete native-ABI
// argument set. Normal JNI lookup may suspend; Fast/CriticalNative lookup is
// routed to the runnable helper instead.
ENTRY art_jni_dlsym_lookup_stub
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR_CFI $fp, 22, ALL_ARGS_SIZE
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  addi.d $fp, $sp, ALL_ARGS_SIZE

  or $a0, xSELF, $zero
  ld.d $t0, $a0, THREAD_TOP_QUICK_FRAME_OFFSET
  srli.d $t0, $t0, 2
  slli.d $t0, $t0, 2
  ld.d $t0, $t0, 0
  ld.wu $t0, $t0, ART_METHOD_ACCESS_FLAGS_OFFSET
#ifdef ART_USE_RESTRICTED_MODE
  lu12i.w $t1, 0x80
#else
  lu12i.w $t1, 0x180
#endif
  and $t0, $t0, $t1
  bnez $t0, .Llookup_runnable
  bl artFindNativeMethod
  b .Llookup_done
.Llookup_runnable:
  bl artFindNativeMethodRunnable
.Llookup_done:
  or $t0, $a0, $zero
  RESTORE_GPR_CFI $fp, 22, ALL_ARGS_SIZE
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  RESTORE_ALL_ARGS_DECREASE_FRAME 16
  beqz $t0, .Llookup_return
  jirl $zero, $t0, 0
.Llookup_return:
  jirl $zero, $ra, 0
END art_jni_dlsym_lookup_stub
