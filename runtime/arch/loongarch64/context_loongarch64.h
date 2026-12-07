/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_CONTEXT_LOONGARCH64_H_
#define ART_RUNTIME_ARCH_LOONGARCH64_CONTEXT_LOONGARCH64_H_

#include <android-base/logging.h>

#include "arch/context.h"
#include "registers_loongarch64.h"

namespace art HIDDEN {
namespace loongarch64 {

class LoongArch64Context final : public Context {
 public:
  LoongArch64Context() { Reset(); }

  void Reset() override;
  void FillCalleeSaves(uint8_t* frame, const QuickMethodFrameInfo& frame_info) override;
  void SetSP(uintptr_t value) override { SetGPR(SP, value); }
  void SetPC(uintptr_t value) override { SetGPR(kPC, value); }
  // xPC of nterp.
  void SetNterpDexPC(uintptr_t dex_pc_ptr) override { SetGPR(S1, dex_pc_ptr); }
  void SetArg0(uintptr_t value) override { SetGPR(A0, value); }

  bool IsAccessibleGPR(uint32_t reg) override {
    DCHECK_LT(reg, arraysize(gprs_));
    return gprs_[reg] != nullptr;
  }
  uintptr_t* GetGPRAddress(uint32_t reg) override {
    DCHECK_LT(reg, arraysize(gprs_));
    return gprs_[reg];
  }
  uintptr_t GetGPR(uint32_t reg) override {
    DCHECK_LT(reg, static_cast<uint32_t>(kNumberOfXRegisters));
    DCHECK(IsAccessibleGPR(reg));
    return *gprs_[reg];
  }
  void SetGPR(uint32_t reg, uintptr_t value) override;

  bool IsAccessibleFPR(uint32_t reg) override {
    DCHECK_LT(reg, static_cast<uint32_t>(kNumberOfFRegisters));
    return fprs_[reg] != nullptr;
  }
  uintptr_t GetFPR(uint32_t reg) override {
    DCHECK(IsAccessibleFPR(reg));
    return *fprs_[reg];
  }
  void SetFPR(uint32_t reg, uintptr_t value) override;

  void SmashCallerSaves() override;
  void CopyContextTo(uintptr_t* gprs, uintptr_t* fprs) override;

  static constexpr size_t kPC = kNumberOfXRegisters;

 private:
  uintptr_t* gprs_[kNumberOfXRegisters + 1];
  uint64_t* fprs_[kNumberOfFRegisters];
  uintptr_t sp_;
  uintptr_t pc_;
  uintptr_t arg0_;
};

}  // namespace loongarch64
}  // namespace art

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_CONTEXT_LOONGARCH64_H_
