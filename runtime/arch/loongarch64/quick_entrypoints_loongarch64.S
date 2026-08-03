/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "asm_support_loongarch64.S"

// ArtMethod::Invoke() receives arguments as 4-byte Dalvik slots. Keep a
// managed transition frame below a copied argument area; overflow arguments
// therefore already occupy the locations expected by quick code.
.macro INVOKE_STUB_CREATE_FRAME
  INCREASE_FRAME 48
  SAVE_GPR xSELF, 8
  SAVE_GPR $a4, 16
  SAVE_GPR $a5, 24
  SAVE_GPR $fp, 32
  SAVE_GPR $ra, 40
  addi.d $fp, $sp, 32
  addi.d $t0, $a2, 15
  srli.d $t0, $t0, 4
  slli.d $t0, $t0, 4
  sub.d $sp, $sp, $t0
  or xSELF, $a3, $zero
  beqz $a2, .Linvoke_copy_done\@
  addi.d $t0, $sp, 8
.Linvoke_copy\@:
  addi.d $a2, $a2, -4
  add.d $t1, $a1, $a2
  ld.w $t2, $t1, 0
  add.d $t1, $t0, $a2
  st.w $t2, $t1, 0
  bnez $a2, .Linvoke_copy\@
.Linvoke_copy_done\@:
  st.d $zero, $sp, 0
.endm

.macro INVOKE_STUB_RETURN
  addi.d $sp, $fp, -32
  RESTORE_GPR xSELF, 8
  RESTORE_GPR $a4, 16
  RESTORE_GPR $a5, 24
  RESTORE_GPR $fp, 32
  RESTORE_GPR $ra, 40
  DECREASE_FRAME 48
  ld.bu $t0, $a5, 0
  addi.d $t1, $zero, 'V'
  beq $t0, $t1, .Linvoke_return_done\@
  addi.d $t1, $zero, 'D'
  beq $t0, $t1, .Linvoke_return_double\@
  addi.d $t1, $zero, 'F'
  beq $t0, $t1, .Linvoke_return_float\@
  st.d $a0, $a4, 0
  b .Linvoke_return_done\@
.Linvoke_return_double\@:
  fst.d $fa0, $a4, 0
  b .Linvoke_return_done\@
.Linvoke_return_float\@:
  fst.s $fa0, $a4, 0
.Linvoke_return_done\@:
  jirl $zero, $ra, 0
.endm

// Load an integer/reference/long parameter if an argument GPR remains.
.macro INVOKE_LOAD_GPR load, size, sfx
  addi.d $t0, $t0, \size
  addi.d $t5, $zero, 7
  beq $t3, $t5, .Linvoke_loop\sfx
  beqz $t3, .Linvoke_gpr0\sfx\@
  addi.d $t5, $zero, 1
  beq $t3, $t5, .Linvoke_gpr1\sfx\@
  addi.d $t5, $zero, 2
  beq $t3, $t5, .Linvoke_gpr2\sfx\@
  addi.d $t5, $zero, 3
  beq $t3, $t5, .Linvoke_gpr3\sfx\@
  addi.d $t5, $zero, 4
  beq $t3, $t5, .Linvoke_gpr4\sfx\@
  addi.d $t5, $zero, 5
  beq $t3, $t5, .Linvoke_gpr5\sfx\@
  \load $a7, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr0\sfx\@:
  \load $a1, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr1\sfx\@:
  \load $a2, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr2\sfx\@:
  \load $a3, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr3\sfx\@:
  \load $a4, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr4\sfx\@:
  \load $a5, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr5\sfx\@:
  \load $a6, $t0, -\size
.Linvoke_gpr_loaded\sfx\@:
  addi.d $t3, $t3, 1
  b .Linvoke_loop\sfx
.endm

.macro INVOKE_LOAD_FPR load, size, sfx
  addi.d $t0, $t0, \size
  addi.d $t5, $zero, 8
  beq $t4, $t5, .Linvoke_loop\sfx
  beqz $t4, .Linvoke_fpr0\sfx\@
  addi.d $t5, $zero, 1
  beq $t4, $t5, .Linvoke_fpr1\sfx\@
  addi.d $t5, $zero, 2
  beq $t4, $t5, .Linvoke_fpr2\sfx\@
  addi.d $t5, $zero, 3
  beq $t4, $t5, .Linvoke_fpr3\sfx\@
  addi.d $t5, $zero, 4
  beq $t4, $t5, .Linvoke_fpr4\sfx\@
  addi.d $t5, $zero, 5
  beq $t4, $t5, .Linvoke_fpr5\sfx\@
  addi.d $t5, $zero, 6
  beq $t4, $t5, .Linvoke_fpr6\sfx\@
  \load $fa7, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr0\sfx\@:
  \load $fa0, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr1\sfx\@:
  \load $fa1, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr2\sfx\@:
  \load $fa2, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr3\sfx\@:
  \load $fa3, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr4\sfx\@:
  \load $fa4, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr5\sfx\@:
  \load $fa5, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr6\sfx\@:
  \load $fa6, $t0, -\size
.Linvoke_fpr_loaded\sfx\@:
  addi.d $t4, $t4, 1
  b .Linvoke_loop\sfx
.endm

.macro INVOKE_STUB_LOAD_ALL_ARGS instance, sfx
  addi.d $t1, $a5, 1
  addi.d $t0, $sp, 8
  addi.d $t3, $zero, 0
  addi.d $t4, $zero, 0
  .if \instance
    ld.wu $a1, $t0, 0
    addi.d $t0, $t0, 4
    addi.d $t3, $t3, 1
  .endif
.Linvoke_loop\sfx:
  ld.bu $t2, $t1, 0
  addi.d $t1, $t1, 1
  beqz $t2, .Linvoke_call\sfx
  addi.d $t5, $zero, 'L'
  beq $t2, $t5, .Linvoke_ref\sfx
  addi.d $t5, $zero, 'J'
  beq $t2, $t5, .Linvoke_long\sfx
  addi.d $t5, $zero, 'F'
  beq $t2, $t5, .Linvoke_float\sfx
  addi.d $t5, $zero, 'D'
  beq $t2, $t5, .Linvoke_double\sfx
  INVOKE_LOAD_GPR ld.w, 4, \sfx
.Linvoke_ref\sfx:
  INVOKE_LOAD_GPR ld.wu, 4, \sfx
.Linvoke_long\sfx:
  INVOKE_LOAD_GPR ld.d, 8, \sfx
.Linvoke_float\sfx:
  INVOKE_LOAD_FPR fld.s, 4, \sfx
.Linvoke_double\sfx:
  INVOKE_LOAD_FPR fld.d, 8, \sfx
.Linvoke_call\sfx:
.endm

// void art_quick_invoke_stub(ArtMethod*, uint32_t*, uint32_t, Thread*, JValue*, char*).
ENTRY art_quick_invoke_stub
  INVOKE_STUB_CREATE_FRAME
  INVOKE_STUB_LOAD_ALL_ARGS 1, _instance
  ld.d $t0, $a0, ART_METHOD_QUICK_CODE_OFFSET_64
  jirl $ra, $t0, 0
  INVOKE_STUB_RETURN
END art_quick_invoke_stub

ENTRY art_quick_invoke_static_stub
  INVOKE_STUB_CREATE_FRAME
  INVOKE_STUB_LOAD_ALL_ARGS 0, _static
  ld.d $t0, $a0, ART_METHOD_QUICK_CODE_OFFSET_64
  jirl $ra, $t0, 0
  INVOKE_STUB_RETURN
END art_quick_invoke_static_stub

/* extern "C" void art_quick_osr_stub(void* stack, size_t stack_size,
 *                                      const uint8_t* native_pc, JValue* result,
 *                                      char* shorty, Thread* self); */
ENTRY art_quick_osr_stub
  // ArtMethod*, padding, result, fs0-fs7, fp/s0-s8 and RA.
  INCREASE_FRAME 176
  st.d $zero, $sp, 0
  SAVE_GPR $a3, 16
  SAVE_FPR $fs0, 24
  SAVE_FPR $fs1, 32
  SAVE_FPR $fs2, 40
  SAVE_FPR $fs3, 48
  SAVE_FPR $fs4, 56
  SAVE_FPR $fs5, 64
  SAVE_FPR $fs6, 72
  SAVE_FPR $fs7, 80
  SAVE_GPR $fp, 88
  SAVE_GPR $s0, 96
  SAVE_GPR $s1, 104
  SAVE_GPR $s2, 112
  SAVE_GPR $s3, 120
  SAVE_GPR $s4, 128
  SAVE_GPR $s5, 136
  SAVE_GPR $s6, 144
  SAVE_GPR $s7, 152
  SAVE_GPR xSELF, 160
  SAVE_GPR $ra, 168
  addi.d $fp, $sp, 88
  or xSELF, $a5, $zero
  bl .Losr_entry

  RESTORE_GPR $a3, 16
  RESTORE_FPR $fs0, 24
  RESTORE_FPR $fs1, 32
  RESTORE_FPR $fs2, 40
  RESTORE_FPR $fs3, 48
  RESTORE_FPR $fs4, 56
  RESTORE_FPR $fs5, 64
  RESTORE_FPR $fs6, 72
  RESTORE_FPR $fs7, 80
  RESTORE_GPR $fp, 88
  RESTORE_GPR $s0, 96
  RESTORE_GPR $s1, 104
  RESTORE_GPR $s2, 112
  RESTORE_GPR $s3, 120
  RESTORE_GPR $s4, 128
  RESTORE_GPR $s5, 136
  RESTORE_GPR $s6, 144
  RESTORE_GPR $s7, 152
  RESTORE_GPR xSELF, 160
  RESTORE_GPR $ra, 168
  DECREASE_FRAME 176
  st.d $a0, $a3, 0
  jirl $zero, $ra, 0

.Losr_entry:
  // Build the OSR method frame below this wrapper and copy its slots
  // backward, preserving overlap with the source snapshot.
  addi.d $t1, $sp, -8
  sub.d $sp, $sp, $a1
  addi.d $a1, $a1, -8
  st.d $ra, $t1, 0
  add.d $t0, $a0, $a1
.Losr_copy:
  addi.d $t0, $t0, -8
  ld.d $t2, $t0, 0
  addi.d $t1, $t1, -8
  st.d $t2, $t1, 0
  bne $t1, $sp, .Losr_copy
  jirl $zero, $a2, 0
END art_quick_osr_stub

// Allocation slow paths. We deliberately generate the complete allocator
// surface through ART's C++ entrypoints before adding a LoongArch-specific
// bump-pointer fast path; this keeps allocation, GC visibility and exception
// delivery correct for every allocator configuration.
.macro RETURN_OR_DELIVER_ALLOC_RESULT
  bnez $a0, .Lalloc_return\@
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.Lalloc_return\@:
  RESTORE_SAVE_REFS_ONLY_FRAME
  movgr2fr.d $fa0, $a0
  jirl $zero, $ra, 0
.endm

// No LoongArch deoptimization register protocol exists yet; allocation
// helpers return either a non-null reference or leave a pending exception.
.macro RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
  RETURN_OR_DELIVER_ALLOC_RESULT
.endm

// The generic field stubs below use the same slow-path convention as the
// allocation stubs.  A full save-everything/deoptimization frame is still a
// separate LoongArch task; these paths deliberately do not speculate or use
// a register-only fast path before that ABI is available.
.macro RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION is_ref = 0
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  bnez $t0, .Lfield_exception\@
  RESTORE_SAVE_REFS_ONLY_FRAME
  jirl $zero, $ra, 0
.Lfield_exception\@:
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.endm

.macro RETURN_REF_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION
  RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION 1
.endm

.macro RETURN_OR_DEOPT_IF_INT_RESULT_IS_ZERO_OR_DELIVER
  beqz $a0, .Lfield_return\@
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.Lfield_return\@:
  RESTORE_SAVE_REFS_ONLY_FRAME
  jirl $zero, $ra, 0
.endm

.macro ONE_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a1, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

.macro TWO_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a2, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

.macro THREE_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a3, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

.macro FOUR_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a4, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

// Exception helpers return a Context* and never return to the current quick
// frame. The save-everything layout is required for a precise long jump.
.macro NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING name, entrypoint
ENTRY \name
  SETUP_SAVE_EVERYTHING_FRAME
  or $a0, xSELF, $zero
  bl \entrypoint
  bl art_quick_do_long_jump
  break 0
END \name
.endm

.macro TWO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING name, entrypoint
ENTRY \name
  SETUP_SAVE_EVERYTHING_FRAME
  or $a2, xSELF, $zero
  bl \entrypoint
  bl art_quick_do_long_jump
  break 0
END \name
.endm

.macro ONE_ARG_RUNTIME_EXCEPTION name, entrypoint
ENTRY \name
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a1, xSELF, $zero
  bl \entrypoint
  bl art_quick_do_long_jump
  break 0
END \name
.endm

// Compiled code requests deoptimization with the kind in a0. Preserve the
// complete machine state so the runtime can resume in the interpreter.
.extern artDeoptimizeFromCompiledCode
ENTRY art_quick_deoptimize_from_compiled_code
  SETUP_SAVE_EVERYTHING_FRAME
  or $a1, xSELF, $zero
  bl artDeoptimizeFromCompiledCode
  bl art_quick_do_long_jump
  break 0
END art_quick_deoptimize_from_compiled_code

.extern artStringBuilderAppend
ENTRY art_quick_string_builder_append
  SETUP_SAVE_REFS_ONLY_FRAME
  addi.d $a1, $sp, (FRAME_SIZE_SAVE_REFS_ONLY + 8)
  or $a2, xSELF, $zero
  bl artStringBuilderAppend
  RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
END art_quick_string_builder_append

.extern artMethodEntryHook
ENTRY art_quick_method_entry_hook
  SETUP_SAVE_EVERYTHING_FRAME
  ld.d $a0, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artMethodEntryHook
  bnez $a0, 1f
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
1:
  bl art_quick_do_long_jump
  break 0
END art_quick_method_entry_hook

.extern artMethodExitHook
ENTRY art_quick_method_exit_hook
  SETUP_SAVE_EVERYTHING_FRAME
  addi.d $a3, $sp, 8
  addi.d $a2, $sp, 264
  addi.d $a1, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a0, xSELF, $zero
  bl artMethodExitHook
  bnez $a0, 1f
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
1:
  bl art_quick_do_long_jump
  break 0
END art_quick_method_exit_hook

// a0 contains the receiver class and t5 points at the inline-cache metadata.
// Cache updates are hints; racing stores may lose an entry but cannot affect
// managed-code correctness. Fill the first empty slot and mark a full cache
// megamorphic by overwriting its final slot.
ENTRY art_quick_update_inline_cache
#if (INLINE_CACHE_SIZE != 5)
#error "INLINE_CACHE_SIZE not as expected."
#endif
  addi.d $t5, $t5, INLINE_CACHE_CLASSES_OFFSET
  ld.wu $t6, $t5, 0
  beqz $t6, 1f
  ld.wu $t6, $t5, 4
  beqz $t6, 2f
  ld.wu $t6, $t5, 8
  beqz $t6, 3f
  ld.wu $t6, $t5, 12
  beqz $t6, 4f
  st.w $a0, $t5, 16
  jirl $zero, $ra, 0
1:
  st.w $a0, $t5, 0
  jirl $zero, $ra, 0
2:
  st.w $a0, $t5, 4
  jirl $zero, $ra, 0
3:
  st.w $a0, $t5, 8
  jirl $zero, $ra, 0
4:
  st.w $a0, $t5, 12
  jirl $zero, $ra, 0
END art_quick_update_inline_cache

// Entry from managed code for a non-trivial check-cast. Keep the initial
// implementation on the architecture-neutral runtime path; this remains
// correct for read barriers and moving collectors without a LoongArch fast
// subtype check.
.extern artInstanceOfFromCode
.extern artThrowClassCastExceptionForObject
ENTRY art_quick_check_instance_of
  // Bit-string type checks use a null target class to request the exception
  // path directly.
  beqz $a1, .Lthrow_class_cast_exception

  INCREASE_FRAME 32
  SAVE_GPR $a0, 0
  SAVE_GPR $a1, 8
  SAVE_GPR $ra, 24
  bl artInstanceOfFromCode
  or $t0, $a0, $zero
  RESTORE_GPR $a0, 0
  RESTORE_GPR $a1, 8
  RESTORE_GPR $ra, 24
  DECREASE_FRAME 32
  beqz $t0, .Lthrow_class_cast_exception
  jirl $zero, $ra, 0

.Lthrow_class_cast_exception:
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a2, xSELF, $zero
  bl artThrowClassCastExceptionForObject
  bl art_quick_do_long_jump
  break 0
END art_quick_check_instance_of

// Correct architecture-neutral object-array store slow path. The C++ helper
// performs assignability checks, read barriers, heap poisoning and the write
// barrier; a non-null result is the context for exception delivery.
.extern artAputObjectFromCode
ENTRY art_quick_aput_obj
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a3, xSELF, $zero
  bl artAputObjectFromCode
  bnez $a0, 1f
  RESTORE_SAVE_REFS_ONLY_FRAME
  jirl $zero, $ra, 0
1:
  bl art_quick_do_long_jump
  break 0
END art_quick_aput_obj

NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING \
    art_quick_throw_null_pointer_exception, artThrowNullPointerExceptionFromCode

.extern artThrowNullPointerExceptionFromSignal
ENTRY art_quick_throw_null_pointer_exception_from_signal
  // The fault handler placed the managed return PC at sp and the fault
  // address in ra. Grow that reservation into a save-everything frame while
  // retaining the return PC in the normal ra spill slot.
  .cfi_def_cfa_offset 8
  .cfi_rel_offset 1, 0
  INCREASE_FRAME (FRAME_SIZE_SAVE_EVERYTHING - 8)
  SETUP_SAVE_EVERYTHING_FRAME RUNTIME_SAVE_EVERYTHING_METHOD_OFFSET, 0, 0
  or $a0, $ra, $zero
  or $a1, xSELF, $zero
  bl artThrowNullPointerExceptionFromSignal
  bl art_quick_do_long_jump
  break 0
END art_quick_throw_null_pointer_exception_from_signal

NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING art_quick_throw_div_zero, artThrowDivZeroFromCode
TWO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING \
    art_quick_throw_array_bounds, artThrowArrayBoundsFromCode
TWO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING \
    art_quick_throw_string_bounds, artThrowStringBoundsFromCode
NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING art_quick_throw_stack_overflow, artThrowStackOverflowFromCode
ONE_ARG_RUNTIME_EXCEPTION art_quick_deliver_exception, artDeliverExceptionFromCode

ENTRY art_quick_test_suspend
  SETUP_SAVE_EVERYTHING_FRAME RUNTIME_SAVE_EVERYTHING_FOR_SUSPEND_CHECK_METHOD_OFFSET
  or $a0, xSELF, $zero
  bl artTestSuspendFromCode
  bnez $a0, .Ltest_suspend_deoptimize
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
.Ltest_suspend_deoptimize:
  bl art_quick_do_long_jump
  break 0
END art_quick_test_suspend

// The JIT compile request is allowed to return normally. The managed method
// is immediately above the save-everything frame on entry.
ENTRY art_quick_compile_optimized
  SETUP_SAVE_EVERYTHING_FRAME
  ld.d $a0, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a1, xSELF, $zero
  bl artCompileOptimized
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
END art_quick_compile_optimized

ENTRY art_quick_compile_baseline
  SETUP_SAVE_EVERYTHING_FRAME
  ld.d $a0, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a1, xSELF, $zero
  bl artCompileBaseline
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
END art_quick_compile_baseline

.macro RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  beqz $t0, .Lquick_return\@
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.Lquick_return\@:
  jirl $zero, $ra, 0
.endm

// Method-handle and invoke-custom slow paths hand a GC-visible argument
// frame to ART, which returns the result in a0 (mirrored to fa0 for FP
// callers). The generic hidden-receiver variant remains disabled by ART for
// non-x86 targets.
ENTRY art_quick_invoke_polymorphic
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a0, $a1, $zero
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artInvokePolymorphic
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_invoke_polymorphic

ENTRY art_quick_invoke_custom
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artInvokeCustom
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_invoke_custom

#include "arch/quick_alloc_entrypoints.S"
GENERATE_ALL_ALLOC_ENTRYPOINTS

// Shared definitions generate all static and instance get/set slow paths.
// They are placed after the LoongArch downcall and return macros above.
#include "arch/quick_field_entrypoints.S"
GENERATE_FIELD_ENTRYPOINTS

// Type and string resolution always takes the dex cache index in a0 and
// receives Thread::Current() in a1. Static initialization uses the same
// calling convention with a Class* argument.
ONE_ARG_DOWNCALL art_quick_initialize_static_storage, \
                 artInitializeStaticStorageFromCode, \
                 RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
ONE_ARG_DOWNCALL art_quick_resolve_type, artResolveTypeFromCode, \
                 RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
ONE_ARG_DOWNCALL art_quick_resolve_type_and_verify_access, \
                 artResolveTypeAndVerifyAccessFromCode, \
                 RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
ONE_ARG_DOWNCALL art_quick_resolve_method_handle, artResolveMethodHandleFromCode, \
                 RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
ONE_ARG_DOWNCALL art_quick_resolve_method_type, artResolveMethodTypeFromCode, \
                 RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
ONE_ARG_DOWNCALL art_quick_resolve_string, artResolveStringFromCode, \
                 RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER

// Monitor operations use the runtime implementation until a LoongArch
// thin-lock fast path is added.  Both variants are retained because ART
// selects the no-inline form when lock tracing is enabled.
ONE_ARG_DOWNCALL art_quick_lock_object, artLockObjectFromCode, \
                 RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION
ONE_ARG_DOWNCALL art_quick_lock_object_no_inline, artLockObjectFromCode, \
                 RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION
ONE_ARG_DOWNCALL art_quick_unlock_object, artUnlockObjectFromCode, \
                 RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION
ONE_ARG_DOWNCALL art_quick_unlock_object_no_inline, artUnlockObjectFromCode, \
                 RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION

// Proxy calls use a refs-and-args frame so a moving GC can update the receiver
// and all managed arguments while the runtime reflects into the invocation
// handler.
ENTRY art_quick_proxy_invoke_handler
  SETUP_SAVE_REFS_AND_ARGS_FRAME_WITH_METHOD_IN_A0
  or $a2, xSELF, $zero
  or $a3, $sp, $zero
  bl artQuickProxyInvokeHandler
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  bnez $t0, .Lproxy_exception
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  jirl $zero, $ra, 0
.Lproxy_exception:
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
END art_quick_proxy_invoke_handler

// Marshal a managed quick frame to the platform JNI ABI. The runtime helper
// writes eight GPRs, eight FPRs, the @CriticalNative hidden method argument,
// and the native-call stack pointer into the reserved area.
ENTRY art_quick_generic_jni_trampoline
  SETUP_SAVE_REFS_AND_ARGS_FRAME_WITH_METHOD_IN_A0
  or $fp, $sp, $zero

  // GENERIC_JNI_TRAMPOLINE_RESERVED_AREA is 5120 bytes, larger than an
  // addi immediate; materialize it without using r21.
  lu12i.w $t0, 1
  addi.d $t0, $t0, 1024
  sub.d $sp, $sp, $t0
  or $a0, xSELF, $zero
  or $a1, $fp, $zero
  or $a2, $sp, $zero
  bl artQuickGenericJniTrampoline
  beqz $a0, .Lgeneric_jni_exception

  or $t2, $a0, $zero
  ld.d $a0, $sp, 0
  ld.d $a1, $sp, 8
  ld.d $a2, $sp, 16
  ld.d $a3, $sp, 24
  ld.d $a4, $sp, 32
  ld.d $a5, $sp, 40
  ld.d $a6, $sp, 48
  ld.d $a7, $sp, 56
  fld.d $fa0, $sp, 64
  fld.d $fa1, $sp, 72
  fld.d $fa2, $sp, 80
  fld.d $fa3, $sp, 88
  fld.d $fa4, $sp, 96
  fld.d $fa5, $sp, 104
  fld.d $fa6, $sp, 112
  fld.d $fa7, $sp, 120
  ld.d $t0, $sp, 128
  ld.d $t1, $sp, 136
  or $sp, $t1, $zero
  jirl $ra, $t2, 0

  // artQuickGenericJniEndTrampoline returns the integer result in a0; copy
  // the floating result through a2 as raw bits for float/double JNI returns.
  or $a1, $a0, $zero
  or $a0, xSELF, $zero
  movfr2gr.d $a2, $fa0
  bl artQuickGenericJniEndTrampoline
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  bnez $t0, .Lgeneric_jni_exception
  or $sp, $fp, $zero
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  jirl $zero, $ra, 0

.Lgeneric_jni_exception:
  // fp remains the managed-frame SP both before and after the native call.
  or $sp, $fp, $zero
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
END art_quick_generic_jni_trampoline

// Managed quick ABI -> switch interpreter bridge.
// a0 is the target ArtMethod. The refs-and-args frame makes all live
// references visible to GC while artQuickToInterpreterBridge executes.
ENTRY art_quick_to_interpreter_bridge
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artQuickToInterpreterBridge
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  bnez $t0, .Lbridge_exception
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  jirl $zero, $ra, 0
.Lbridge_exception:
  // The refs-and-args callee-save frame is still installed, so the runtime
  // can construct the long-jump context directly from it.
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
END art_quick_to_interpreter_bridge

// Resolve the method in a0 and branch straight to the generated quick code.
// The saved frame is intentionally retained on the exception path: delivery
// needs THREAD_TOP_QUICK_FRAME to describe this managed transition.
ENTRY art_quick_resolution_trampoline
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a2, xSELF, $zero
  or $a3, $sp, $zero
  bl artQuickResolutionTrampoline
  beqz $a0, .Lresolution_exception

  // t0 is caller-save and is not restored by this callee-save frame.
  or $t0, $a0, $zero
  ld.d $a0, $sp, 0                 // Reload the resolved method.
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  jirl $zero, $t0, 0

.Lresolution_exception:
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
END art_quick_resolution_trampoline

// Obsolete compiled methods always transfer to the runtime, which returns a
// long-jump Context after selecting the interpreter/deoptimization path.
ENTRY art_invoke_obsolete_method_stub
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a1, xSELF, $zero
  bl artInvokeObsoleteMethod
  bl art_quick_do_long_jump
  break 0
END art_invoke_obsolete_method_stub

// Shared slow path for unresolved managed invokes. The helper returns the
// resolved ArtMethod in a0 and its quick entrypoint in a1. Keep the frame
// live until the null result has been converted into an exception long jump.
.macro INVOKE_TRAMPOLINE_BODY cxx_name
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a2, xSELF, $zero
  or $a3, $sp, $zero
  bl \cxx_name
  beqz $a0, .Linvoke_exception\@
  or $t0, $a1, $zero
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  jirl $zero, $t0, 0
.Linvoke_exception\@:
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.endm

.macro INVOKE_TRAMPOLINE c_name, cxx_name
ENTRY \c_name
  INVOKE_TRAMPOLINE_BODY \cxx_name
END \c_name
.endm

INVOKE_TRAMPOLINE art_quick_invoke_interface_trampoline_with_access_check, artInvokeInterfaceTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_static_trampoline_with_access_check, artInvokeStaticTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_direct_trampoline_with_access_check, artInvokeDirectTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_super_trampoline_with_access_check, artInvokeSuperTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_virtual_trampoline_with_access_check, artInvokeVirtualTrampolineWithAccessCheck

// t0 carries the hidden interface ArtMethod argument on the quick ABI. A
// table lookup fast path can be added later; this correct slow path lets the
// runtime populate and use the conflict table without allocating r21.
ENTRY art_quick_imt_conflict_trampoline
  or $a0, $t0, $zero
  INVOKE_TRAMPOLINE_BODY artInvokeInterfaceTrampoline
END art_quick_imt_conflict_trampoline

// Restore a Context returned by artDeliverPendingExceptionFromCode or a
// deoptimization entrypoint. Context has 33 GPR slots (r0-r31, PC) followed
// by 32 FPR slots. r2/$tp and r21 are deliberately not restored.
ENTRY art_quick_do_long_jump
  INCREASE_FRAME 528
  or $a1, $sp, $zero
  addi.d $a2, $sp, LOONGARCH64_LONG_JUMP_GPRS_SIZE
  bl artContextCopyForLongJump

  // a0 points at the floating-point register image.
  addi.d $a0, $sp, LOONGARCH64_LONG_JUMP_GPRS_SIZE
  fld.d $fa0,  $a0, 8*0
  fld.d $fa1,  $a0, 8*1
  fld.d $fa2,  $a0, 8*2
  fld.d $fa3,  $a0, 8*3
  fld.d $fa4,  $a0, 8*4
  fld.d $fa5,  $a0, 8*5
  fld.d $fa6,  $a0, 8*6
  fld.d $fa7,  $a0, 8*7
  fld.d $ft0,  $a0, 8*8
  fld.d $ft1,  $a0, 8*9
  fld.d $ft2,  $a0, 8*10
  fld.d $ft3,  $a0, 8*11
  fld.d $ft4,  $a0, 8*12
  fld.d $ft5,  $a0, 8*13
  fld.d $ft6,  $a0, 8*14
  fld.d $ft7,  $a0, 8*15
  fld.d $ft8,  $a0, 8*16
  fld.d $ft9,  $a0, 8*17
  fld.d $ft10, $a0, 8*18
  fld.d $ft11, $a0, 8*19
  fld.d $ft12, $a0, 8*20
  fld.d $ft13, $a0, 8*21
  fld.d $ft14, $a0, 8*22
  fld.d $ft15, $a0, 8*23
  fld.d $fs0,  $a0, 8*24
  fld.d $fs1,  $a0, 8*25
  fld.d $fs2,  $a0, 8*26
  fld.d $fs3,  $a0, 8*27
  fld.d $fs4,  $a0, 8*28
  fld.d $fs5,  $a0, 8*29
  fld.d $fs6,  $a0, 8*30
  fld.d $fs7,  $a0, 8*31

  // Restore GPRs. Keep t0/t1 as temporaries for the final SP/PC handoff.
  ld.d $ra,  $sp, 8*1
  ld.d $a0,  $sp, 8*4
  ld.d $a1,  $sp, 8*5
  ld.d $a2,  $sp, 8*6
  ld.d $a3,  $sp, 8*7
  ld.d $a4,  $sp, 8*8
  ld.d $a5,  $sp, 8*9
  ld.d $a6,  $sp, 8*10
  ld.d $a7,  $sp, 8*11
  ld.d $t2,  $sp, 8*14
  ld.d $t3,  $sp, 8*15
  ld.d $t4,  $sp, 8*16
  ld.d $t5,  $sp, 8*17
  ld.d $t6,  $sp, 8*18
  ld.d $t7,  $sp, 8*19
  ld.d $t8,  $sp, 8*20
  ld.d $fp,  $sp, 8*22
  ld.d $s0,  $sp, 8*23
  ld.d $s1,  $sp, 8*24
  ld.d $s2,  $sp, 8*25
  ld.d $s3,  $sp, 8*26
  ld.d $s4,  $sp, 8*27
  ld.d $s5,  $sp, 8*28
  ld.d $s6,  $sp, 8*29
  ld.d $s7,  $sp, 8*30
  ld.d $s8,  $sp, 8*31
  ld.d $t0,  $sp, 8*3
  ld.d $t1,  $sp, 8*32
  or $sp, $t0, $zero
  jirl $zero, $t1, 0
END art_quick_do_long_jump
