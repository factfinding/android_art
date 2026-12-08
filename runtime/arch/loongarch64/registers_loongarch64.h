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

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_REGISTERS_LOONGARCH64_H_
#define ART_RUNTIME_ARCH_LOONGARCH64_REGISTERS_LOONGARCH64_H_

#include <iosfwd>

#include "base/macros.h"

namespace art HIDDEN {
namespace loongarch64 {

// LoongArch ELF psABI general-purpose register numbers.
enum XRegister {
  ZERO = 0,
  RA = 1,
  TP = 2,       // ELF TLS thread pointer; unavailable to ART's allocator.
  SP = 3,
  A0 = 4,
  A1 = 5,
  A2 = 6,
  A3 = 7,
  A4 = 8,
  A5 = 9,
  A6 = 10,
  A7 = 11,
  T0 = 12,
  T1 = 13,
  T2 = 14,
  T3 = 15,
  T4 = 16,
  T5 = 17,
  T6 = 18,
  T7 = 19,
  T8 = 20,
  RESERVED = 21,  // Reserved by the ELF psABI; never allocate.
  FP = 22,        // Also known as S9.
  S0 = 23,
  S1 = 24,
  S2 = 25,
  S3 = 26,
  S4 = 27,
  S5 = 28,
  S6 = 29,
  S7 = 30,
  S8 = 31,

  kNumberOfXRegisters = 32,
  kNoXRegister = -1,

  TR = S8,  // ART managed-runtime Thread register.

  TMP = T8,   // Reserved for special uses, such as assembler macro instructions.
  TMP2 = T7,  // Reserved for special uses, such as assembler macro instructions.
};

std::ostream& operator<<(std::ostream& os, const XRegister& rhs);

// LoongArch ELF psABI floating-point register numbers.
enum FRegister {
  FA0 = 0,
  FA1 = 1,
  FA2 = 2,
  FA3 = 3,
  FA4 = 4,
  FA5 = 5,
  FA6 = 6,
  FA7 = 7,
  FT0 = 8,
  FT1 = 9,
  FT2 = 10,
  FT3 = 11,
  FT4 = 12,
  FT5 = 13,
  FT6 = 14,
  FT7 = 15,
  FT8 = 16,
  FT9 = 17,
  FT10 = 18,
  FT11 = 19,
  FT12 = 20,
  FT13 = 21,
  FT14 = 22,
  FT15 = 23,
  FS0 = 24,
  FS1 = 25,
  FS2 = 26,
  FS3 = 27,
  FS4 = 28,
  FS5 = 29,
  FS6 = 30,
  FS7 = 31,

  kNumberOfFRegisters = 32,
  kNoFRegister = -1,

  FTMP = FT15,  // Reserved for special uses, such as assembler macro instructions.
};

std::ostream& operator<<(std::ostream& os, const FRegister& rhs);

// Floating point condition flags. All of them are caller-saved.
enum FccRegister {
  FCC0 = 0,
  FCC1 = 1,
  FCC2 = 2,
  FCC3 = 3,
  FCC4 = 4,
  FCC5 = 5,
  FCC6 = 6,
  FCC7 = 7,

  kNumberOfFccRegisters = 8,
};

std::ostream& operator<<(std::ostream& os, const FccRegister& rhs);

}  // namespace loongarch64
}  // namespace art

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_REGISTERS_LOONGARCH64_H_
