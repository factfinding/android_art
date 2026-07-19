/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "context_loongarch64.h"

#include "base/bit_utils.h"
#include "base/bit_utils_iterator.h"
#include "quick/quick_method_frame_info.h"
#include "thread-current-inl.h"

extern "C" __attribute__((weak)) void __hwasan_handle_longjmp(const void* sp_dst);

namespace art HIDDEN {
namespace loongarch64 {

static constexpr uint64_t kZeroValue = 0;

void LoongArch64Context::Reset() {
  std::fill_n(gprs_, arraysize(gprs_), nullptr);
  std::fill_n(fprs_, arraysize(fprs_), nullptr);
  gprs_[SP] = &sp_;
  gprs_[kPC] = &pc_;
  gprs_[A0] = &arg0_;
  sp_ = kBadGprBase + SP;
  pc_ = kBadGprBase + kPC;
  arg0_ = 0;
}

void LoongArch64Context::FillCalleeSaves(
    uint8_t* frame, const QuickMethodFrameInfo& frame_info) {
  DCHECK_NE(frame_info.CoreSpillMask() & (1u << RA), 0u);
  const size_t frame_size = frame_info.FrameSizeInBytes();
  gprs_[RA] = CalleeSaveAddress<InstructionSet::kLoongArch64>(frame, 0, frame_size);
  int spill_pos = 1;
  for (uint32_t reg : HighToLowBits(frame_info.CoreSpillMask() & ~(1u << RA))) {
    DCHECK_NE(reg, static_cast<uint32_t>(RESERVED));
    gprs_[reg] = CalleeSaveAddress<InstructionSet::kLoongArch64>(frame, spill_pos++, frame_size);
  }
  DCHECK_EQ(spill_pos, POPCOUNT(frame_info.CoreSpillMask()));
  for (uint32_t reg : HighToLowBits(frame_info.FpSpillMask())) {
    fprs_[reg] = CalleeSaveAddress<InstructionSet::kLoongArch64>(frame, spill_pos++, frame_size);
  }
  DCHECK_EQ(spill_pos,
            POPCOUNT(frame_info.CoreSpillMask()) + POPCOUNT(frame_info.FpSpillMask()));
}

void LoongArch64Context::SetGPR(uint32_t reg, uintptr_t value) {
  DCHECK_LT(reg, arraysize(gprs_));
  DCHECK_NE(reg, static_cast<uint32_t>(ZERO));
  DCHECK_NE(reg, static_cast<uint32_t>(RESERVED));
  DCHECK(IsAccessibleGPR(reg));
  *gprs_[reg] = value;
}

void LoongArch64Context::SetFPR(uint32_t reg, uintptr_t value) {
  DCHECK_LT(reg, static_cast<uint32_t>(kNumberOfFRegisters));
  DCHECK(IsAccessibleFPR(reg));
  *fprs_[reg] = value;
}

void LoongArch64Context::SmashCallerSaves() {
  gprs_[ZERO] = const_cast<uint64_t*>(&kZeroValue);
  for (uint32_t reg = A0; reg <= A7; ++reg) {
    gprs_[reg] = nullptr;
  }
  gprs_[A0] = const_cast<uint64_t*>(&kZeroValue);
  for (uint32_t reg = T0; reg <= T8; ++reg) {
    gprs_[reg] = nullptr;
  }
  for (uint32_t reg = FA0; reg <= FT15; ++reg) {
    fprs_[reg] = nullptr;
  }
}

void LoongArch64Context::CopyContextTo(uintptr_t* gprs, uintptr_t* fprs) {
  DCHECK_EQ(SP, 3);
  for (size_t i = 0; i < arraysize(gprs_); ++i) {
    gprs[i] = gprs_[i] != nullptr ? *gprs_[i] : kBadGprBase + i;
  }
  for (size_t i = 0; i < arraysize(fprs_); ++i) {
    fprs[i] = fprs_[i] != nullptr ? *fprs_[i] : kBadFprBase + i;
  }
  // r21 is reserved by the psABI and r31 is ART's managed Thread Register.
  gprs[RESERVED] = 0;
  gprs[TR] = reinterpret_cast<uintptr_t>(Thread::Current());
  if (__hwasan_handle_longjmp != nullptr) {
    __hwasan_handle_longjmp(reinterpret_cast<void*>(gprs[SP]));
  }
}

}  // namespace loongarch64
}  // namespace art
