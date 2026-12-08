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

#include "managed_register_loongarch64.h"

#include "base/globals.h"
#include "gtest/gtest.h"

namespace art HIDDEN {
namespace loongarch64 {

TEST(LoongArch64ManagedRegister, NoRegister) {
  LoongArch64ManagedRegister reg = ManagedRegister::NoRegister().AsLoongArch64();
  EXPECT_TRUE(reg.IsNoRegister());
  EXPECT_TRUE(reg.Equals(ManagedRegister::NoRegister()));
  EXPECT_FALSE(reg.Overlaps(reg));
}

TEST(LoongArch64ManagedRegister, XRegister) {
  for (int i = 0; i != kNumberOfXRegisters; ++i) {
    LoongArch64ManagedRegister reg =
        LoongArch64ManagedRegister::FromXRegister(static_cast<XRegister>(i));
    EXPECT_FALSE(reg.IsNoRegister());
    EXPECT_TRUE(reg.IsXRegister());
    EXPECT_FALSE(reg.IsFRegister());
    EXPECT_EQ(i, reg.AsXRegister());
  }
}

TEST(LoongArch64ManagedRegister, FRegister) {
  for (int i = 0; i != kNumberOfFRegisters; ++i) {
    LoongArch64ManagedRegister reg =
        LoongArch64ManagedRegister::FromFRegister(static_cast<FRegister>(i));
    EXPECT_FALSE(reg.IsNoRegister());
    EXPECT_FALSE(reg.IsXRegister());
    EXPECT_TRUE(reg.IsFRegister());
    EXPECT_EQ(i, reg.AsFRegister());
  }
}

TEST(LoongArch64ManagedRegister, EqualsAndOverlaps) {
  static constexpr int kNumberOfRegisters =
      static_cast<int>(kNumberOfXRegisters) + static_cast<int>(kNumberOfFRegisters);
  auto get_reg = [](int i) {
    if (i < kNumberOfXRegisters) {
      return LoongArch64ManagedRegister::FromXRegister(static_cast<XRegister>(i));
    }
    return LoongArch64ManagedRegister::FromFRegister(
        static_cast<FRegister>(i - kNumberOfXRegisters));
  };
  for (int i = 0; i != kNumberOfRegisters; ++i) {
    EXPECT_FALSE(get_reg(i).Equals(ManagedRegister::NoRegister()));
    EXPECT_FALSE(get_reg(i).Overlaps(ManagedRegister::NoRegister().AsLoongArch64()));
    for (int j = 0; j != kNumberOfRegisters; ++j) {
      EXPECT_EQ(i == j, get_reg(i).Equals(get_reg(j)));
      EXPECT_EQ(i == j, get_reg(i).Overlaps(get_reg(j)));
    }
  }
}

}  // namespace loongarch64
}  // namespace art
