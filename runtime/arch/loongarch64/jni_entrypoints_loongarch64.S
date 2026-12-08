/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "asm_support_loongarch64.S"

.macro JNI_SAVE_MANAGED_ARGS_TRAMPOLINE name, cxx_name, arg1 = "none"
  .extern \cxx_name
ENTRY \name
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  .ifnc \arg1, none
    or $a0, \arg1, $zero
  .endif
  bl \cxx_name
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  RESTORE_ALL_ARGS_DECREASE_FRAME 16
  jirl $zero, $ra, 0
END \name
.endm

.macro JNI_SAVE_RETURN_VALUE_TRAMPOLINE name, cxx_name, arg1, arg2 = "none"
  .extern \cxx_name
ENTRY \name
  INCREASE_FRAME 32
  st.d $a0, $sp, 0
  fst.d $fa0, $sp, 8
  SAVE_GPR_CFI $ra, 1, 24
  or $a0, \arg1, $zero
  .ifnc \arg2, none
    or $a1, \arg2, $zero
  .endif
  bl \cxx_name
  ld.d $a0, $sp, 0
  fld.d $fa0, $sp, 8
  RESTORE_GPR_CFI $ra, 1, 24
  DECREASE_FRAME 32
  jirl $zero, $ra, 0
END \name
.endm

// JNI dlsym lookup stub for @CriticalNative. The arguments follow the native ABI and t0 is the
// hidden argument: the @CriticalNative method if the caller is a JNI stub, the calling method if
// compiled managed code calls the native function directly, or a tagged method (bit 0) if the
// caller is the generic JNI trampoline.
ENTRY art_jni_dlsym_lookup_critical_stub
  // Generic JNI already has a managed frame, so art_jni_dlsym_lookup_stub can be used.
  andi $t8, $t0, 1
  beqz $t8, .Lcritical_not_generic_jni
  b art_jni_dlsym_lookup_stub

.Lcritical_not_generic_jni:
  // Get the size of the stack arguments, and of the return address if the JNI stub saved it
  // above them. It is a multiple of 16.
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR $t0, ALL_ARGS_SIZE
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  or $a0, $t0, $zero
  or $a1, $ra, $zero
  bl artCriticalNativeFrameSize
  or $t2, $a0, $zero
  RESTORE_GPR $t0, ALL_ARGS_SIZE
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  RESTORE_ALL_ARGS_DECREASE_FRAME 16

  // Reserve a SaveRefsAndArgs managed frame, either for the actual runtime method or for a
  // GenericJNI frame, which has the same layout but a native method and a tag. 16 more bytes
  // hold our own return address and padding.
  INCREASE_FRAME (FRAME_SIZE_SAVE_REFS_AND_ARGS + 16)

  // The return address for the managed stack walk is ra if a JNI stub made a tail call. If the
  // JNI stub saved its return address, it is the last value that the loop below copies. For a
  // direct call from compiled code it is ra, stored further down.
  or $t4, $ra, $zero

  // Move the stack arguments down, below the managed frame. t1 becomes its address.
  addi.d $t1, $sp, 16
  beqz $t2, .Lcritical_skip_copy_args
.Lcritical_copy_args_loop:
  ld.d $t3, $t1, FRAME_SIZE_SAVE_REFS_AND_ARGS
  ld.d $t4, $t1, (FRAME_SIZE_SAVE_REFS_AND_ARGS + 8)
  addi.d $t2, $t2, -16
  st.d $t3, $t1, -16
  st.d $t4, $t1, -8
  addi.d $t1, $t1, 16
  bnez $t2, .Lcritical_copy_args_loop
.Lcritical_skip_copy_args:

  // The runtime must not look at the arguments here, since they follow the native ABI. The
  // registers are unchanged, so there is no CFI for the spills until fp has the frame address.
  fst.d $fa0, $t1, 8
  fst.d $fa1, $t1, 16
  fst.d $fa2, $t1, 24
  fst.d $fa3, $t1, 32
  fst.d $fa4, $t1, 40
  fst.d $fa5, $t1, 48
  fst.d $fa6, $t1, 56
  fst.d $fa7, $t1, 64
  st.d $a1, $t1, 72
  st.d $a2, $t1, 80
  st.d $a3, $t1, 88
  st.d $a4, $t1, 96
  st.d $a5, $t1, 104
  st.d $a6, $t1, 112
  st.d $a7, $t1, 120
  st.d $fp, $t1, 128
  st.d $s0, $t1, 136
  st.d $s1, $t1, 144
  st.d $s2, $t1, 152
  st.d $s3, $t1, 160
  st.d $s4, $t1, 168
  st.d $s5, $t1, 176
  st.d $s6, $t1, 184
  st.d $s7, $t1, 192
  st.d $t4, $t1, (FRAME_SIZE_SAVE_REFS_AND_ARGS - 8)  // Already there if there are stack args.

  // Keep the frame address in fp. Only fp and s0 change below.
  or $fp, $t1, $zero
  CFI_EXPRESSION_BREG 22, 22, 128
  CFI_EXPRESSION_BREG 23, 22, 136

  // Our own return address differs from the one of the managed frame if the JNI stub saved its
  // return address. Keep it below the managed frame.
  st.d $ra, $fp, -8
  CFI_EXPRESSION_BREG 1, 22, -8

  ld.wu $t2, $t0, ART_METHOD_ACCESS_FLAGS_OFFSET
  addi.d $t1, $fp, 1              // Managed SP with the tag of a GenericJNI frame.
  BRANCH_IF_BIT_SET $t2, $t2, ACCESS_FLAGS_METHOD_IS_NATIVE_BIT, .Lcritical_store_method

  // Direct call from compiled managed code: t0 is the caller. The managed return address is ra,
  // and the frame belongs to the SaveRefsAndArgs runtime method, which takes no tag.
  st.d $ra, $fp, (FRAME_SIZE_SAVE_REFS_AND_ARGS - 8)
  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, RUNTIME_SAVE_REFS_AND_ARGS_METHOD_OFFSET
  or $t1, $fp, $zero

.Lcritical_store_method:
  st.d $t0, $fp, 0
  st.d $t1, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET

  // The frame has no slot for a0. Keep it in s0, which was saved above.
  or $s0, $a0, $zero
  or $a0, xSELF, $zero
  bl artFindNativeMethodRunnable
  or $t0, $a0, $zero
  or $a0, $s0, $zero

  ld.d $ra, $fp, -8
  .cfi_restore 1
  addi.d $t1, $fp, -16            // The end of the moved stack arguments.

  fld.d $fa0, $fp, 8
  fld.d $fa1, $fp, 16
  fld.d $fa2, $fp, 24
  fld.d $fa3, $fp, 32
  fld.d $fa4, $fp, 40
  fld.d $fa5, $fp, 48
  fld.d $fa6, $fp, 56
  fld.d $fa7, $fp, 64
  ld.d $a1, $fp, 72
  ld.d $a2, $fp, 80
  ld.d $a3, $fp, 88
  ld.d $a4, $fp, 96
  ld.d $a5, $fp, 104
  ld.d $a6, $fp, 112
  ld.d $a7, $fp, 120
  // s1-s7 are unchanged unless a moving GC updated references of a direct caller.
  ld.d $s1, $fp, 144
  ld.d $s2, $fp, 152
  ld.d $s3, $fp, 160
  ld.d $s4, $fp, 168
  ld.d $s5, $fp, 176
  ld.d $s6, $fp, 184
  ld.d $s7, $fp, 192
  ld.d $s0, $fp, 136
  .cfi_restore 23
  ld.d $fp, $fp, 128              // Last, because the CFI depends on it.
  .cfi_restore 22

  // Check for an exception before the arguments are moved back, to keep the return address of
  // the managed frame.
  CFI_REMEMBER_STATE
  beqz $t0, .Lcritical_deliver_exception

  // Move the stack arguments back.
  beq $t1, $sp, .Lcritical_skip_copy_args_back
.Lcritical_copy_args_back_loop:
  ld.d $t3, $t1, -16
  ld.d $t4, $t1, -8
  st.d $t3, $t1, FRAME_SIZE_SAVE_REFS_AND_ARGS
  st.d $t4, $t1, (FRAME_SIZE_SAVE_REFS_AND_ARGS + 8)
  addi.d $t1, $t1, -16
  bne $t1, $sp, .Lcritical_copy_args_back_loop
.Lcritical_skip_copy_args_back:

  DECREASE_FRAME (FRAME_SIZE_SAVE_REFS_AND_ARGS + 16)
  jirl $zero, $t0, 0

.Lcritical_deliver_exception:
  CFI_RESTORE_STATE_AND_DEF_CFA (FRAME_SIZE_SAVE_REFS_AND_ARGS + 16)
  // A method that catches the exception needs all callee-saves, including fs0-fs7, which the
  // SaveRefsAndArgs frame does not have. Replace it with a SaveAllCalleeSaves frame that ends at
  // the same address and so keeps the return address. The arguments do not matter any more, but
  // leave their area allocated to keep the CFA simple.
#if FRAME_SIZE_SAVE_ALL_CALLEE_SAVES > FRAME_SIZE_SAVE_REFS_AND_ARGS
#error "Expanding the stack frame from kSaveRefsAndArgs to kSaveAllCalleeSaves is not implemented."
#endif
  DECREASE_FRAME (FRAME_SIZE_SAVE_REFS_AND_ARGS - FRAME_SIZE_SAVE_ALL_CALLEE_SAVES)
  addi.d $t1, $t1, (16 + FRAME_SIZE_SAVE_REFS_AND_ARGS - FRAME_SIZE_SAVE_ALL_CALLEE_SAVES)

  fst.d $fs0, $t1, 16
  fst.d $fs1, $t1, 24
  fst.d $fs2, $t1, 32
  fst.d $fs3, $t1, 40
  fst.d $fs4, $t1, 48
  fst.d $fs5, $t1, 56
  fst.d $fs6, $t1, 64
  fst.d $fs7, $t1, 72
  st.d $fp, $t1, 80
  st.d $s0, $t1, 88
  st.d $s1, $t1, 96
  st.d $s2, $t1, 104
  st.d $s3, $t1, 112
  st.d $s4, $t1, 120
  st.d $s5, $t1, 128
  st.d $s6, $t1, 136
  st.d $s7, $t1, 144

  or $fp, $t1, $zero
  CFI_EXPRESSION_BREG 22, 22, 80
  st.d $ra, $fp, -8
  CFI_EXPRESSION_BREG 1, 22, -8

  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, RUNTIME_SAVE_ALL_CALLEE_SAVES_METHOD_OFFSET
  st.d $t0, $fp, 0
  st.d $fp, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
  DELIVER_PENDING_EXCEPTION_FRAME_READY
END art_jni_dlsym_lookup_critical_stub

// JNI transition helpers preserve either all managed arguments or the native
// return value while calling their C++ slow paths.
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_read_barrier, artJniReadBarrier
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_method_start, artJniMethodStart, xSELF
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_method_entry_hook, artJniMethodEntryHook, xSELF
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_monitored_method_start, artJniMonitoredMethodStart, xSELF
JNI_SAVE_RETURN_VALUE_TRAMPOLINE art_jni_method_end, artJniMethodEnd, xSELF
JNI_SAVE_RETURN_VALUE_TRAMPOLINE art_jni_monitored_method_end, artJniMonitoredMethodEnd, xSELF

// Entry points from JNI stubs for synchronized methods. t0 holds the object, which is not null.
// All argument registers are preserved when locking and the return registers when unlocking.
// The callee-saves were saved by the stub.
ENTRY art_jni_lock_object
  LOCK_OBJECT_FAST_PATH $t0, art_jni_lock_object_no_inline, 0
END art_jni_lock_object

.extern artLockObjectFromCode
ENTRY art_jni_lock_object_no_inline
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  or $a0, $t0, $zero
  or $a1, xSELF, $zero
  bl artLockObjectFromCode
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  bnez $a0, 1f
  RESTORE_ALL_ARGS_DECREASE_FRAME 16
  jirl $zero, $ra, 0
  .cfi_adjust_cfa_offset (ALL_ARGS_SIZE + 16)
1:
  // The arguments do not matter any more. Deliver from the transition frame of the JNI stub.
  DECREASE_FRAME (ALL_ARGS_SIZE + 16)
  DELIVER_PENDING_EXCEPTION_FRAME_READY
END art_jni_lock_object_no_inline

// Failure to unlock is fatal, so the slow path does not check for exceptions.
ENTRY art_jni_unlock_object
  UNLOCK_OBJECT_FAST_PATH $t0, art_jni_unlock_object_no_inline, 0
END art_jni_unlock_object

JNI_SAVE_RETURN_VALUE_TRAMPOLINE art_jni_unlock_object_no_inline, artJniUnlockObject, $t0, xSELF
