/*
 * Copyright (C) 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "jni_macro_assembler_loongarch64.h"

#include "base/bit_utils_iterator.h"
#include "dwarf/register.h"
#include "entrypoints/quick/quick_entrypoints.h"
#include "gc_root.h"
#include "jni/indirect_reference_table.h"
#include "lock_word.h"
#include "managed_register_loongarch64.h"
#include "offsets.h"
#include "stack_reference.h"
#include "thread.h"

namespace art HIDDEN {
namespace loongarch64 {

static constexpr size_t kSpillSize = 8;  // Both GPRs and FPRs

static std::pair<uint32_t, uint32_t> GetCoreAndFpSpillMasks(
    ArrayRef<const ManagedRegister> callee_save_regs) {
  uint32_t core_spill_mask = 0u;
  uint32_t fp_spill_mask = 0u;
  for (ManagedRegister r : callee_save_regs) {
    LoongArch64ManagedRegister reg = r.AsLoongArch64();
    if (reg.IsXRegister()) {
      core_spill_mask |= 1u << reg.AsXRegister();
    } else {
      DCHECK(reg.IsFRegister());
      fp_spill_mask |= 1u << reg.AsFRegister();
    }
  }
  DCHECK_EQ(callee_save_regs.size(),
            dchecked_integral_cast<size_t>(POPCOUNT(core_spill_mask) + POPCOUNT(fp_spill_mask)));
  return {core_spill_mask, fp_spill_mask};
}

#define __ asm_.

LoongArch64JNIMacroAssembler::~LoongArch64JNIMacroAssembler() {
}

void LoongArch64JNIMacroAssembler::FinalizeCode() {
  __ FinalizeCode();
}

void LoongArch64JNIMacroAssembler::BuildFrame(size_t frame_size,
                                              ManagedRegister method_reg,
                                              ArrayRef<const ManagedRegister> callee_save_regs) {
  // Increase frame to required size.
  DCHECK_ALIGNED(frame_size, kStackAlignment);
  // Must at least have space for Method* if we're going to spill it.
  DCHECK_GE(frame_size,
            (callee_save_regs.size() + (method_reg.IsRegister() ? 1u : 0u)) * kSpillSize);
  IncreaseFrameSize(frame_size);

  // Save callee-saves.
  auto [core_spill_mask, fp_spill_mask] = GetCoreAndFpSpillMasks(callee_save_regs);
  size_t offset = frame_size;
  if ((core_spill_mask & (1u << RA)) != 0u) {
    offset -= kSpillSize;
    __ StoreD(RA, SP, offset);
    __ cfi().RelOffset(dwarf::Reg::LoongArch64Core(RA), offset);
  }
  for (uint32_t reg : HighToLowBits(core_spill_mask & ~(1u << RA))) {
    offset -= kSpillSize;
    __ StoreD(enum_cast<XRegister>(reg), SP, offset);
    __ cfi().RelOffset(dwarf::Reg::LoongArch64Core(enum_cast<XRegister>(reg)), offset);
  }
  for (uint32_t reg : HighToLowBits(fp_spill_mask)) {
    offset -= kSpillSize;
    __ FstoreD(enum_cast<FRegister>(reg), SP, offset);
    __ cfi().RelOffset(dwarf::Reg::LoongArch64Fp(enum_cast<FRegister>(reg)), offset);
  }

  if (method_reg.IsRegister()) {
    // Write ArtMethod*.
    DCHECK_EQ(A0, method_reg.AsLoongArch64().AsXRegister());
    __ StoreD(A0, SP, 0);
  }
}

void LoongArch64JNIMacroAssembler::RemoveFrame(size_t frame_size,
                                               ArrayRef<const ManagedRegister> callee_save_regs,
                                               [[maybe_unused]] bool may_suspend) {
  cfi().RememberState();

  // Restore callee-saves.
  auto [core_spill_mask, fp_spill_mask] = GetCoreAndFpSpillMasks(callee_save_regs);
  size_t offset = frame_size - callee_save_regs.size() * kSpillSize;
  for (uint32_t reg : LowToHighBits(fp_spill_mask)) {
    __ FloadD(enum_cast<FRegister>(reg), SP, offset);
    __ cfi().Restore(dwarf::Reg::LoongArch64Fp(enum_cast<FRegister>(reg)));
    offset += kSpillSize;
  }
  for (uint32_t reg : LowToHighBits(core_spill_mask & ~(1u << RA))) {
    __ LoadD(enum_cast<XRegister>(reg), SP, offset);
    __ cfi().Restore(dwarf::Reg::LoongArch64Core(enum_cast<XRegister>(reg)));
    offset += kSpillSize;
  }
  if ((core_spill_mask & (1u << RA)) != 0u) {
    __ LoadD(RA, SP, offset);
    __ cfi().Restore(dwarf::Reg::LoongArch64Core(RA));
    offset += kSpillSize;
  }
  DCHECK_EQ(offset, frame_size);

  // Decrease the frame size.
  DecreaseFrameSize(frame_size);

  // Return to RA.
  __ Ret();

  // The CFI should be restored for any code that follows the exit block.
  __ cfi().RestoreState();
  __ cfi().DefCFAOffset(frame_size);
}

void LoongArch64JNIMacroAssembler::IncreaseFrameSize(size_t adjust) {
  if (adjust != 0u) {
    CHECK_ALIGNED(adjust, kStackAlignment);
    int64_t adjustment = dchecked_integral_cast<int64_t>(adjust);
    __ AddConst64(SP, SP, -adjustment);
    __ cfi().AdjustCFAOffset(adjustment);
  }
}

void LoongArch64JNIMacroAssembler::DecreaseFrameSize(size_t adjust) {
  if (adjust != 0u) {
    CHECK_ALIGNED(adjust, kStackAlignment);
    int64_t adjustment = dchecked_integral_cast<int64_t>(adjust);
    __ AddConst64(SP, SP, adjustment);
    __ cfi().AdjustCFAOffset(-adjustment);
  }
}

ManagedRegister LoongArch64JNIMacroAssembler::CoreRegisterWithSize(ManagedRegister src,
                                                                   size_t size) {
  DCHECK(src.AsLoongArch64().IsXRegister());
  DCHECK(size == 4u || size == 8u) << size;
  return src;
}

void LoongArch64JNIMacroAssembler::Store(FrameOffset offs, ManagedRegister m_src, size_t size) {
  LoongArch64ManagedRegister sp = LoongArch64ManagedRegister::FromXRegister(SP);
  Store(sp, MemberOffset(offs.Int32Value()), m_src, size);
}

void LoongArch64JNIMacroAssembler::Store(ManagedRegister m_base,
                                         MemberOffset offs,
                                         ManagedRegister m_src,
                                         size_t size) {
  LoongArch64ManagedRegister base = m_base.AsLoongArch64();
  LoongArch64ManagedRegister src = m_src.AsLoongArch64();
  if (src.IsXRegister()) {
    if (size == 4u) {
      __ StoreW(src.AsXRegister(), base.AsXRegister(), offs.Int32Value());
    } else {
      CHECK_EQ(8u, size);
      __ StoreD(src.AsXRegister(), base.AsXRegister(), offs.Int32Value());
    }
  } else {
    CHECK(src.IsFRegister()) << src;
    if (size == 4u) {
      __ FstoreS(src.AsFRegister(), base.AsXRegister(), offs.Int32Value());
    } else {
      CHECK_EQ(8u, size);
      __ FstoreD(src.AsFRegister(), base.AsXRegister(), offs.Int32Value());
    }
  }
}

void LoongArch64JNIMacroAssembler::StoreRawPtr(FrameOffset offs, ManagedRegister m_src) {
  LoongArch64ManagedRegister sp = LoongArch64ManagedRegister::FromXRegister(SP);
  Store(sp, MemberOffset(offs.Int32Value()), m_src, static_cast<size_t>(kLoongArch64PointerSize));
}

void LoongArch64JNIMacroAssembler::StoreStackPointerToThread(ThreadOffset64 offs, bool tag_sp) {
  XRegister src = SP;
  ScratchRegisterScope srs(&asm_);
  if (tag_sp) {
    XRegister tmp = srs.AllocateXRegister();
    __ Ori(tmp, SP, 0x2);
    src = tmp;
  }
  __ StoreD(src, TR, offs.Int32Value());
}

void LoongArch64JNIMacroAssembler::Load(ManagedRegister m_dest, FrameOffset offs, size_t size) {
  LoongArch64ManagedRegister sp = LoongArch64ManagedRegister::FromXRegister(SP);
  Load(m_dest, sp, MemberOffset(offs.Int32Value()), size);
}

void LoongArch64JNIMacroAssembler::Load(ManagedRegister m_dest,
                                        ManagedRegister m_base,
                                        MemberOffset offs,
                                        size_t size) {
  LoongArch64ManagedRegister base = m_base.AsLoongArch64();
  LoongArch64ManagedRegister dest = m_dest.AsLoongArch64();
  if (dest.IsXRegister()) {
    if (size == 4u) {
      // The LP64D native calling convention specifies that integers narrower than 64 bits are
      // widened according to the sign of their type up to 32 bits, then sign-extended to 64 bits.
      // The managed ABI already passes integral values this way in registers
      // and correctly widened to 32 bits on the stack. The `Load()` must sign-extend narrower
      // types here to pass integral values correctly to the native call.
      // For `float` args, the upper 32 bits are undefined, so this is fine for them as well.
      __ LoadW(dest.AsXRegister(), base.AsXRegister(), offs.Int32Value());
    } else {
      CHECK_EQ(8u, size);
      __ LoadD(dest.AsXRegister(), base.AsXRegister(), offs.Int32Value());
    }
  } else {
    CHECK(dest.IsFRegister()) << dest;
    if (size == 4u) {
      __ FloadS(dest.AsFRegister(), base.AsXRegister(), offs.Int32Value());
    } else {
      CHECK_EQ(8u, size);
      __ FloadD(dest.AsFRegister(), base.AsXRegister(), offs.Int32Value());
    }
  }
}

void LoongArch64JNIMacroAssembler::LoadRawPtrFromThread(ManagedRegister m_dest,
                                                        ThreadOffset64 offs) {
  LoongArch64ManagedRegister tr = LoongArch64ManagedRegister::FromXRegister(TR);
  Load(m_dest, tr, MemberOffset(offs.Int32Value()), static_cast<size_t>(kLoongArch64PointerSize));
}

void LoongArch64JNIMacroAssembler::LoadGcRootWithoutReadBarrier(ManagedRegister m_dest,
                                                                ManagedRegister m_base,
                                                                MemberOffset offs) {
  LoongArch64ManagedRegister base = m_base.AsLoongArch64();
  LoongArch64ManagedRegister dest = m_dest.AsLoongArch64();
  static_assert(sizeof(uint32_t) == sizeof(GcRoot<mirror::Object>));
  __ LoadWu(dest.AsXRegister(), base.AsXRegister(), offs.Int32Value());
}

void LoongArch64JNIMacroAssembler::LoadStackReference(ManagedRegister m_dest, FrameOffset offs) {
  // `StackReference<>` and `GcRoot<>` have the same underlying representation, namely
  // `CompressedReference<>`. And `StackReference<>` does not need a read barrier.
  static_assert(sizeof(uint32_t) == sizeof(mirror::CompressedReference<mirror::Object>));
  static_assert(sizeof(uint32_t) == sizeof(StackReference<mirror::Object>));
  static_assert(sizeof(uint32_t) == sizeof(GcRoot<mirror::Object>));
  LoadGcRootWithoutReadBarrier(
      m_dest, LoongArch64ManagedRegister::FromXRegister(SP), MemberOffset(offs.Int32Value()));
}

void LoongArch64JNIMacroAssembler::MoveArguments(ArrayRef<ArgumentLocation> dests,
                                                 ArrayRef<ArgumentLocation> srcs,
                                                 ArrayRef<FrameOffset> refs) {
  size_t arg_count = dests.size();
  DCHECK_EQ(arg_count, srcs.size());
  DCHECK_EQ(arg_count, refs.size());

  auto get_mask = [](ManagedRegister reg) -> uint64_t {
    LoongArch64ManagedRegister managed_reg = reg.AsLoongArch64();
    if (managed_reg.IsXRegister()) {
      size_t core_reg_number = static_cast<size_t>(managed_reg.AsXRegister());
      DCHECK_LT(core_reg_number, 32u);
      return UINT64_C(1) << core_reg_number;
    } else {
      DCHECK(managed_reg.IsFRegister());
      size_t fp_reg_number = static_cast<size_t>(managed_reg.AsFRegister());
      DCHECK_LT(fp_reg_number, 32u);
      return (UINT64_C(1) << 32u) << fp_reg_number;
    }
  };

  // Collect registers to move while storing/copying args to stack slots.
  // Convert processed references to `jobject`.
  uint64_t src_regs = 0u;
  uint64_t dest_regs = 0u;
  for (size_t i = 0; i != arg_count; ++i) {
    const ArgumentLocation& src = srcs[i];
    const ArgumentLocation& dest = dests[i];
    const FrameOffset ref = refs[i];
    if (ref != kInvalidReferenceOffset) {
      DCHECK_EQ(src.GetSize(), kObjectReferenceSize);
      DCHECK_EQ(dest.GetSize(), static_cast<size_t>(kLoongArch64PointerSize));
    } else {
      DCHECK(src.GetSize() == 4u || src.GetSize() == 8u) << src.GetSize();
      DCHECK(dest.GetSize() == 4u || dest.GetSize() == 8u) << dest.GetSize();
      DCHECK_LE(src.GetSize(), dest.GetSize());
    }
    if (dest.IsRegister()) {
      if (src.IsRegister() && src.GetRegister().Equals(dest.GetRegister())) {
        // No move is necessary but we may need to convert a reference to a `jobject`.
        if (ref != kInvalidReferenceOffset) {
          CreateJObject(dest.GetRegister(), ref, src.GetRegister(), /*null_allowed=*/ i != 0u);
        }
      } else {
        if (src.IsRegister()) {
          src_regs |= get_mask(src.GetRegister());
        }
        dest_regs |= get_mask(dest.GetRegister());
      }
    } else {
      ScratchRegisterScope srs(&asm_);
      LoongArch64ManagedRegister reg = src.IsRegister()
          ? src.GetRegister().AsLoongArch64()
          : LoongArch64ManagedRegister::FromXRegister(srs.AllocateXRegister());
      if (!src.IsRegister()) {
        if (ref != kInvalidReferenceOffset) {
          // We're loading the reference only for comparison with null, so it does not matter
          // if we sign- or zero-extend but let's correctly zero-extend the reference anyway.
          __ LoadWu(reg.AsLoongArch64().AsXRegister(), SP, src.GetFrameOffset().SizeValue());
        } else {
          Load(reg, src.GetFrameOffset(), src.GetSize());
        }
      }
      if (ref != kInvalidReferenceOffset) {
        DCHECK_NE(i, 0u);
        CreateJObject(reg, ref, reg, /*null_allowed=*/ true);
      }
      Store(dest.GetFrameOffset(), reg, dest.GetSize());
    }
  }

  // Fill destination registers.
  // There should be no cycles, so this simple algorithm should make progress.
  while (dest_regs != 0u) {
    uint64_t old_dest_regs = dest_regs;
    for (size_t i = 0; i != arg_count; ++i) {
      const ArgumentLocation& src = srcs[i];
      const ArgumentLocation& dest = dests[i];
      const FrameOffset ref = refs[i];
      if (!dest.IsRegister()) {
        continue;  // Stored in first loop above.
      }
      uint64_t dest_reg_mask = get_mask(dest.GetRegister());
      if ((dest_reg_mask & dest_regs) == 0u) {
        continue;  // Equals source, or already filled in one of previous iterations.
      }
      if ((dest_reg_mask & src_regs) != 0u) {
        continue;  // Cannot clobber this register yet.
      }
      if (src.IsRegister()) {
        if (ref != kInvalidReferenceOffset) {
          DCHECK_NE(i, 0u);  // The `this` arg remains in the same register (handled above).
          CreateJObject(dest.GetRegister(), ref, src.GetRegister(), /*null_allowed=*/ true);
        } else {
          Move(dest.GetRegister(), src.GetRegister(), dest.GetSize());
        }
        src_regs &= ~get_mask(src.GetRegister());  // Allow clobbering source register.
      } else {
        Load(dest.GetRegister(), src.GetFrameOffset(), src.GetSize());
        // No `jobject` conversion needed. There are enough arg registers in managed ABI
        // to hold all references that yield a register arg `jobject` in native ABI.
        DCHECK_EQ(ref, kInvalidReferenceOffset);
      }
      dest_regs &= ~get_mask(dest.GetRegister());  // Destination register was filled.
    }
    CHECK_NE(old_dest_regs, dest_regs);
    DCHECK_EQ(0u, dest_regs & ~old_dest_regs);
  }
}

void LoongArch64JNIMacroAssembler::Move(ManagedRegister m_dest,
                                        ManagedRegister m_src,
                                        size_t size) {
  // Note: This function is used only for moving between GPRs.
  // FP argument registers hold the same arguments in managed and native ABIs.
  DCHECK(size == 4u || size == 8u) << size;
  LoongArch64ManagedRegister dest = m_dest.AsLoongArch64();
  LoongArch64ManagedRegister src = m_src.AsLoongArch64();
  DCHECK(dest.IsXRegister());
  DCHECK(src.IsXRegister());
  if (!dest.Equals(src)) {
    __ Move(dest.AsXRegister(), src.AsXRegister());
  }
}

void LoongArch64JNIMacroAssembler::Move(ManagedRegister m_dest, size_t value) {
  DCHECK(m_dest.AsLoongArch64().IsXRegister());
  __ Li(m_dest.AsLoongArch64().AsXRegister(), dchecked_integral_cast<int64_t>(value));
}

void LoongArch64JNIMacroAssembler::SignExtend([[maybe_unused]] ManagedRegister mreg,
                                              [[maybe_unused]] size_t size) {
  LOG(FATAL) << "The result is already sign-extended in the native ABI.";
  UNREACHABLE();
}

void LoongArch64JNIMacroAssembler::ZeroExtend([[maybe_unused]] ManagedRegister mreg,
                                              [[maybe_unused]] size_t size) {
  LOG(FATAL) << "The result is already zero-extended in the native ABI.";
  UNREACHABLE();
}

void LoongArch64JNIMacroAssembler::GetCurrentThread(ManagedRegister dest) {
  DCHECK(dest.AsLoongArch64().IsXRegister());
  __ Move(dest.AsLoongArch64().AsXRegister(), TR);
}

void LoongArch64JNIMacroAssembler::GetCurrentThread(FrameOffset offset) {
  __ StoreD(TR, SP, offset.Int32Value());
}

void LoongArch64JNIMacroAssembler::DecodeJNITransitionOrLocalJObject(ManagedRegister m_reg,
                                                                     JNIMacroLabel* slow_path,
                                                                     JNIMacroLabel* resume) {
  // This implements the fast-path of `Thread::DecodeJObject()`.
  constexpr uint32_t kGlobalOrWeakGlobalMask = IndirectReferenceTable::GetGlobalOrWeakGlobalMask();
  static_assert(IsUint<12>(kGlobalOrWeakGlobalMask));
  constexpr uint32_t kIndirectRefKindMask = IndirectReferenceTable::GetIndirectRefKindMask();
  static_assert(IsPowerOfTwo(kIndirectRefKindMask + 1u));
  XRegister reg = m_reg.AsLoongArch64().AsXRegister();
  // Skip test and load for null.
  __ Beqz(reg, LoongArch64JNIMacroLabel::Cast(resume)->AsLoongArch64());
  ScratchRegisterScope srs(&asm_);
  XRegister tmp = srs.AllocateXRegister();
  __ Andi(tmp, reg, kGlobalOrWeakGlobalMask);
  __ Bnez(tmp, LoongArch64JNIMacroLabel::Cast(slow_path)->AsLoongArch64());
  // Clear the indirect reference kind bits.
  __ BstrinsD(reg, ZERO, WhichPowerOf2(kIndirectRefKindMask + 1u) - 1u, 0u);
  __ LoadWu(reg, reg, 0);
}

void LoongArch64JNIMacroAssembler::VerifyObject([[maybe_unused]] ManagedRegister m_src,
                                                [[maybe_unused]] bool could_be_null) {
  // TODO: not validating references.
}

void LoongArch64JNIMacroAssembler::VerifyObject([[maybe_unused]] FrameOffset src,
                                                [[maybe_unused]] bool could_be_null) {
  // TODO: not validating references.
}

void LoongArch64JNIMacroAssembler::Jump(ManagedRegister m_base, Offset offs) {
  LoongArch64ManagedRegister base = m_base.AsLoongArch64();
  CHECK(base.IsXRegister()) << base;
  ScratchRegisterScope srs(&asm_);
  XRegister tmp = srs.AllocateXRegister();
  __ LoadD(tmp, base.AsXRegister(), offs.Int32Value());
  __ Jr(tmp);
}

void LoongArch64JNIMacroAssembler::Call(ManagedRegister m_base, Offset offs) {
  LoongArch64ManagedRegister base = m_base.AsLoongArch64();
  CHECK(base.IsXRegister()) << base;
  __ LoadD(RA, base.AsXRegister(), offs.Int32Value());
  __ Jalr(RA);
}

void LoongArch64JNIMacroAssembler::CallFromThread(ThreadOffset64 offset) {
  Call(LoongArch64ManagedRegister::FromXRegister(TR), offset);
}

void LoongArch64JNIMacroAssembler::TryToTransitionFromRunnableToNative(
    JNIMacroLabel* label,
    ArrayRef<const ManagedRegister> scratch_regs) {
  constexpr uint32_t kNativeStateValue = Thread::StoredThreadStateValue(ThreadState::kNative);
  constexpr uint32_t kRunnableStateValue = Thread::StoredThreadStateValue(ThreadState::kRunnable);
  constexpr ThreadOffset64 thread_flags_offset =
      Thread::ThreadFlagsOffset<kLoongArch64PointerSize>();
  constexpr ThreadOffset64 thread_held_mutex_mutator_lock_offset =
      Thread::HeldMutexOffset<kLoongArch64PointerSize>(kMutatorLock);

  DCHECK_GE(scratch_regs.size(), 2u);
  XRegister scratch = scratch_regs[0].AsLoongArch64().AsXRegister();
  XRegister scratch2 = scratch_regs[1].AsLoongArch64().AsXRegister();

  // CAS release, old_value = kRunnableStateValue, new_value = kNativeStateValue, no flags.
  // Note: A successful LL/SC pair is a full barrier.
  LoongArch64Label retry;
  __ Bind(&retry);
  __ LlW(scratch, TR, thread_flags_offset.Int32Value());
  // If any flags are set, go to the slow path.
  static_assert(kRunnableStateValue == 0u);
  __ Bnez(scratch, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
  __ Li(scratch2, kNativeStateValue);
  __ ScW(scratch2, TR, thread_flags_offset.Int32Value());
  __ Beqz(scratch2, &retry);  // SC sets the register to 1 on success and to 0 on failure.

  // Clear `self->tlsPtr_.held_mutexes[kMutatorLock]`.
  __ StoreD(ZERO, TR, thread_held_mutex_mutator_lock_offset.Int32Value());
}

void LoongArch64JNIMacroAssembler::TryToTransitionFromNativeToRunnable(
    JNIMacroLabel* label,
    ArrayRef<const ManagedRegister> scratch_regs,
    ManagedRegister return_reg) {
  constexpr uint32_t kNativeStateValue = Thread::StoredThreadStateValue(ThreadState::kNative);
  constexpr uint32_t kRunnableStateValue = Thread::StoredThreadStateValue(ThreadState::kRunnable);
  constexpr ThreadOffset64 thread_flags_offset =
      Thread::ThreadFlagsOffset<kLoongArch64PointerSize>();
  constexpr ThreadOffset64 thread_held_mutex_mutator_lock_offset =
      Thread::HeldMutexOffset<kLoongArch64PointerSize>(kMutatorLock);
  constexpr ThreadOffset64 thread_mutator_lock_offset =
      Thread::MutatorLockOffset<kLoongArch64PointerSize>();

  DCHECK_GE(scratch_regs.size(), 2u);
  DCHECK(!scratch_regs[0].AsLoongArch64().Overlaps(return_reg.AsLoongArch64()));
  XRegister scratch = scratch_regs[0].AsLoongArch64().AsXRegister();
  DCHECK(!scratch_regs[1].AsLoongArch64().Overlaps(return_reg.AsLoongArch64()));
  XRegister scratch2 = scratch_regs[1].AsLoongArch64().AsXRegister();

  // CAS acquire, old_value = kNativeStateValue, new_value = kRunnableStateValue, no flags.
  // Note: A successful LL/SC pair is a full barrier.
  LoongArch64Label retry;
  __ Li(scratch2, kNativeStateValue);
  __ Bind(&retry);
  __ LlW(scratch, TR, thread_flags_offset.Int32Value());
  // If any flags are set, or the state is not Native, go to the slow path.
  // (While the thread can theoretically transition between different Suspended states,
  // it would be very unexpected to see a state other than Native at this point.)
  __ Bne(scratch, scratch2, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
  static_assert(kRunnableStateValue == 0u);
  __ Move(scratch, ZERO);
  __ ScW(scratch, TR, thread_flags_offset.Int32Value());
  __ Beqz(scratch, &retry);  // SC sets the register to 1 on success and to 0 on failure.

  // Set `self->tlsPtr_.held_mutexes[kMutatorLock]` to the mutator lock.
  __ LoadD(scratch, TR, thread_mutator_lock_offset.Int32Value());
  __ StoreD(scratch, TR, thread_held_mutex_mutator_lock_offset.Int32Value());
}

void LoongArch64JNIMacroAssembler::SuspendCheck(JNIMacroLabel* label) {
  ScratchRegisterScope srs(&asm_);
  XRegister tmp = srs.AllocateXRegister();
  __ LoadW(tmp, TR, Thread::ThreadFlagsOffset<kLoongArch64PointerSize>().Int32Value());
  static_assert(IsUint<12>(Thread::SuspendOrCheckpointRequestFlags()));
  __ Andi(tmp, tmp, Thread::SuspendOrCheckpointRequestFlags());
  __ Bnez(tmp, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
}

void LoongArch64JNIMacroAssembler::ExceptionPoll(JNIMacroLabel* label) {
  ScratchRegisterScope srs(&asm_);
  XRegister tmp = srs.AllocateXRegister();
  __ LoadD(tmp, TR, Thread::ExceptionOffset<kLoongArch64PointerSize>().Int32Value());
  __ Bnez(tmp, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
}

void LoongArch64JNIMacroAssembler::DeliverPendingException() {
  // Pass exception object as argument.
  // Don't care about preserving A0 as this won't return.
  // Note: The scratch register from `ExceptionPoll()` may have been clobbered.
  __ LoadD(A0, TR, Thread::ExceptionOffset<kLoongArch64PointerSize>().Int32Value());
  CallFromThread(QUICK_ENTRYPOINT_OFFSET(kLoongArch64PointerSize, pDeliverException));
  // Call should never return.
  __ Unimp();
}

std::unique_ptr<JNIMacroLabel> LoongArch64JNIMacroAssembler::CreateLabel() {
  return std::unique_ptr<JNIMacroLabel>(new (asm_.GetAllocator()) LoongArch64JNIMacroLabel());
}

void LoongArch64JNIMacroAssembler::Jump(JNIMacroLabel* label) {
  CHECK(label != nullptr);
  __ B(LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
}

void LoongArch64JNIMacroAssembler::TestGcMarking(JNIMacroLabel* label,
                                                 JNIMacroUnaryCondition cond) {
  CHECK(label != nullptr);

  DCHECK_EQ(Thread::IsGcMarkingSize(), 4u);

  ScratchRegisterScope srs(&asm_);
  XRegister test_reg = srs.AllocateXRegister();
  int32_t is_gc_marking_offset = Thread::IsGcMarkingOffset<kLoongArch64PointerSize>().Int32Value();
  __ LoadW(test_reg, TR, is_gc_marking_offset);
  switch (cond) {
    case JNIMacroUnaryCondition::kZero:
      __ Beqz(test_reg, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
      break;
    case JNIMacroUnaryCondition::kNotZero:
      __ Bnez(test_reg, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
      break;
  }
}

void LoongArch64JNIMacroAssembler::TestMarkBit(ManagedRegister m_ref,
                                               JNIMacroLabel* label,
                                               JNIMacroUnaryCondition cond) {
  XRegister ref = m_ref.AsLoongArch64().AsXRegister();
  ScratchRegisterScope srs(&asm_);
  XRegister tmp = srs.AllocateXRegister();
  __ LoadW(tmp, ref, mirror::Object::MonitorOffset().Int32Value());
  static_assert(LockWord::kMarkBitStateSize == 1u);
  __ BstrpickW(tmp, tmp, LockWord::kMarkBitStateShift, LockWord::kMarkBitStateShift);
  switch (cond) {
    case JNIMacroUnaryCondition::kZero:
      __ Beqz(tmp, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
      break;
    case JNIMacroUnaryCondition::kNotZero:
      __ Bnez(tmp, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
      break;
  }
}

void LoongArch64JNIMacroAssembler::TestByteAndJumpIfNotZero(uintptr_t address,
                                                            JNIMacroLabel* label) {
  int32_t small_offset = dchecked_integral_cast<int32_t>(address & 0xfff) -
                         dchecked_integral_cast<int32_t>((address & 0x800) << 1);
  int64_t remainder = static_cast<int64_t>(address) - small_offset;
  ScratchRegisterScope srs(&asm_);
  XRegister tmp = srs.AllocateXRegister();
  __ Li(tmp, remainder);
  __ LoadB(tmp, tmp, small_offset);
  __ Bnez(tmp, LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
}

void LoongArch64JNIMacroAssembler::Bind(JNIMacroLabel* label) {
  CHECK(label != nullptr);
  __ Bind(LoongArch64JNIMacroLabel::Cast(label)->AsLoongArch64());
}

void LoongArch64JNIMacroAssembler::CreateJObject(ManagedRegister m_dest,
                                                 FrameOffset spilled_reference_offset,
                                                 ManagedRegister m_ref,
                                                 bool null_allowed) {
  LoongArch64ManagedRegister dest = m_dest.AsLoongArch64();
  LoongArch64ManagedRegister ref = m_ref.AsLoongArch64();
  DCHECK(dest.IsXRegister());
  DCHECK(ref.IsXRegister());

  LoongArch64Label null_label;
  if (null_allowed) {
    if (!dest.Equals(ref)) {
      __ Move(dest.AsXRegister(), ZERO);
    }
    __ Beqz(ref.AsXRegister(), &null_label);
  }
  __ AddConst64(dest.AsXRegister(), SP, spilled_reference_offset.Int32Value());
  if (null_allowed) {
    __ Bind(&null_label);
  }
}

#undef __

}  // namespace loongarch64
}  // namespace art
