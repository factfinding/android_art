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

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_INSTRUCTION_SET_FEATURES_LOONGARCH64_H_
#define ART_RUNTIME_ARCH_LOONGARCH64_INSTRUCTION_SET_FEATURES_LOONGARCH64_H_

#include "arch/instruction_set_features.h"
#include "base/macros.h"

namespace art HIDDEN {

class LoongArch64InstructionSetFeatures;
using LoongArch64FeaturesUniquePtr =
    std::unique_ptr<const LoongArch64InstructionSetFeatures>;

// Instruction set features relevant to the LoongArch64 architecture.
//
// ART currently generates only baseline LoongArch64 code, so there are no
// optional features to advertise. Keep a bitmap for serialization compatibility
// and to make adding feature bits later straightforward.
class LoongArch64InstructionSetFeatures final : public InstructionSetFeatures {
 public:
  static LoongArch64FeaturesUniquePtr FromVariant(const std::string& variant,
                                                   std::string* error_msg);
  static LoongArch64FeaturesUniquePtr FromBitmap(uint32_t bitmap);
  static LoongArch64FeaturesUniquePtr FromCppDefines();
  static LoongArch64FeaturesUniquePtr FromCpuInfo();
  static LoongArch64FeaturesUniquePtr FromHwcap();
  static LoongArch64FeaturesUniquePtr FromAssembly();
  static LoongArch64FeaturesUniquePtr FromCpuFeatures();

  bool Equals(const InstructionSetFeatures* other) const override;
  InstructionSet GetInstructionSet() const override {
    return InstructionSet::kLoongArch64;
  }
  uint32_t AsBitmap() const override { return bits_; }
  std::string GetFeatureString() const override;

 protected:
  std::unique_ptr<const InstructionSetFeatures> AddFeaturesFromSplitString(
      const std::vector<std::string>& features, std::string* error_msg) const override;

 private:
  explicit LoongArch64InstructionSetFeatures(uint32_t bits)
      : InstructionSetFeatures(), bits_(bits) {}

  const uint32_t bits_;

  DISALLOW_COPY_AND_ASSIGN(LoongArch64InstructionSetFeatures);
};

}  // namespace art

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_INSTRUCTION_SET_FEATURES_LOONGARCH64_H_
