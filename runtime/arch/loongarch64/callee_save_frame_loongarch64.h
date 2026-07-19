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

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_CALLEE_SAVE_FRAME_LOONGARCH64_H_
#define ART_RUNTIME_ARCH_LOONGARCH64_CALLEE_SAVE_FRAME_LOONGARCH64_H_

#include "arch/instruction_set.h"
#include "base/bit_utils.h"
#include "base/callee_save_type.h"
#include "base/macros.h"
#include "base/pointer_size.h"
#include "quick/quick_method_frame_info.h"
#include "registers_loongarch64.h"
#include "runtime_globals.h"

namespace art HIDDEN {
namespace loongarch64 {

static constexpr uint32_t Bit(XRegister reg) { return UINT32_C(1) << reg; }
static constexpr uint32_t Bit(FRegister reg) { return UINT32_C(1) << reg; }

// RA is always the highest-addressed core spill in an ART quick frame.
static constexpr uint32_t kLoongArch64CalleeSaveAlwaysSpills = Bit(RA);

// psABI callee-saved GPRs, excluding S8 which is reserved as ART's TR.
static constexpr uint32_t kLoongArch64CalleeSaveRefSpills =
    Bit(FP) | Bit(S0) | Bit(S1) | Bit(S2) | Bit(S3) |
    Bit(S4) | Bit(S5) | Bit(S6) | Bit(S7);

// A0 contains ArtMethod*. Save the remaining argument registers.
static constexpr uint32_t kLoongArch64CalleeSaveArgSpills =
    Bit(A1) | Bit(A2) | Bit(A3) | Bit(A4) | Bit(A5) | Bit(A6) | Bit(A7);

static constexpr uint32_t kLoongArch64CalleeSaveAllSpills = 0;

// All allocatable caller-saved GPRs. TP and r21 are psABI-unallocatable;
// SP is restored by frame logic and TR is reserved by ART.
static constexpr uint32_t kLoongArch64CalleeSaveEverythingSpills =
    Bit(A0) | Bit(A1) | Bit(A2) | Bit(A3) | Bit(A4) | Bit(A5) | Bit(A6) | Bit(A7) |
    Bit(T0) | Bit(T1) | Bit(T2) | Bit(T3) | Bit(T4) | Bit(T5) | Bit(T6) | Bit(T7) | Bit(T8);

static_assert((kLoongArch64CalleeSaveEverythingSpills & Bit(TP)) == 0u);
static_assert((kLoongArch64CalleeSaveEverythingSpills & Bit(SP)) == 0u);
static_assert((kLoongArch64CalleeSaveEverythingSpills & Bit(RESERVED)) == 0u);
static_assert((kLoongArch64CalleeSaveEverythingSpills & Bit(TR)) == 0u);

static constexpr uint32_t kLoongArch64CalleeSaveFpSpills = 0;
static constexpr uint32_t kLoongArch64CalleeSaveFpArgSpills =
    Bit(FA0) | Bit(FA1) | Bit(FA2) | Bit(FA3) | Bit(FA4) | Bit(FA5) | Bit(FA6) | Bit(FA7);
static constexpr uint32_t kLoongArch64CalleeSaveFpAllSpills =
    Bit(FS0) | Bit(FS1) | Bit(FS2) | Bit(FS3) | Bit(FS4) | Bit(FS5) | Bit(FS6) | Bit(FS7);
static constexpr uint32_t kLoongArch64CalleeSaveFpEverythingSpills = UINT32_MAX;

class LoongArch64CalleeSaveFrame {
 public:
  static constexpr uint32_t GetCoreSpills(CalleeSaveType type) {
    type = GetCanonicalCalleeSaveType(type);
    return kLoongArch64CalleeSaveAlwaysSpills | kLoongArch64CalleeSaveRefSpills |
           (type == CalleeSaveType::kSaveRefsAndArgs ? kLoongArch64CalleeSaveArgSpills : 0) |
           (type == CalleeSaveType::kSaveAllCalleeSaves ? kLoongArch64CalleeSaveAllSpills : 0) |
           (type == CalleeSaveType::kSaveEverything ?
               kLoongArch64CalleeSaveEverythingSpills : 0);
  }

  static constexpr uint32_t GetFpSpills(CalleeSaveType type) {
    type = GetCanonicalCalleeSaveType(type);
    return kLoongArch64CalleeSaveFpSpills |
           (type == CalleeSaveType::kSaveRefsAndArgs ? kLoongArch64CalleeSaveFpArgSpills : 0) |
           (type == CalleeSaveType::kSaveAllCalleeSaves ? kLoongArch64CalleeSaveFpAllSpills : 0) |
           (type == CalleeSaveType::kSaveEverything ?
               kLoongArch64CalleeSaveFpEverythingSpills : 0);
  }

  static constexpr uint32_t GetFrameSize(CalleeSaveType type) {
    return RoundUp((POPCOUNT(GetCoreSpills(type)) + POPCOUNT(GetFpSpills(type)) +
                    1u /* ArtMethod* */) * static_cast<size_t>(kLoongArch64PointerSize),
                   kStackAlignment);
  }

  static constexpr QuickMethodFrameInfo GetMethodFrameInfo(CalleeSaveType type) {
    return QuickMethodFrameInfo(GetFrameSize(type), GetCoreSpills(type), GetFpSpills(type));
  }

  static constexpr size_t GetFpr1Offset(CalleeSaveType type) {
    return GetFrameSize(type) -
           (POPCOUNT(GetCoreSpills(type)) + POPCOUNT(GetFpSpills(type))) *
               static_cast<size_t>(kLoongArch64PointerSize);
  }

  static constexpr size_t GetGpr1Offset(CalleeSaveType type) {
    return GetFrameSize(type) - POPCOUNT(GetCoreSpills(type)) *
                                    static_cast<size_t>(kLoongArch64PointerSize);
  }

  static constexpr size_t GetReturnPcOffset(CalleeSaveType type) {
    return GetFrameSize(type) - static_cast<size_t>(kLoongArch64PointerSize);
  }
};

static_assert(LoongArch64CalleeSaveFrame::GetFrameSize(CalleeSaveType::kSaveRefsAndArgs) == 208);
static_assert(LoongArch64CalleeSaveFrame::GetFrameSize(CalleeSaveType::kSaveAllCalleeSaves) == 160);
static_assert(LoongArch64CalleeSaveFrame::GetFrameSize(CalleeSaveType::kSaveEverything) == 480);

}  // namespace loongarch64
}  // namespace art

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_CALLEE_SAVE_FRAME_LOONGARCH64_H_
