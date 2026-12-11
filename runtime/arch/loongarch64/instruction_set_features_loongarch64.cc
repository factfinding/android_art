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

#include "instruction_set_features_loongarch64.h"

#include "android-base/stringprintf.h"
#include "base/logging.h"

namespace art HIDDEN {

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromVariant(
    const std::string& variant, [[maybe_unused]] std::string* error_msg) {
  if (variant != "default" && variant != "generic") {
    LOG(WARNING) << "Unexpected CPU variant for LoongArch64 using defaults: " << variant;
  }
  return FromBitmap(0u);
}

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromBitmap(uint32_t bitmap) {
  return LoongArch64FeaturesUniquePtr(new LoongArch64InstructionSetFeatures(bitmap));
}

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromCppDefines() {
  return FromBitmap(0u);
}

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromCpuInfo() {
  return FromCppDefines();
}

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromHwcap() {
  return FromCppDefines();
}

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromAssembly() {
  return FromCppDefines();
}

LoongArch64FeaturesUniquePtr LoongArch64InstructionSetFeatures::FromCpuFeatures() {
  return FromCppDefines();
}

bool LoongArch64InstructionSetFeatures::Equals(const InstructionSetFeatures* other) const {
  return other->GetInstructionSet() == InstructionSet::kLoongArch64 &&
         bits_ == other->AsLoongArch64InstructionSetFeatures()->bits_;
}

std::string LoongArch64InstructionSetFeatures::GetFeatureString() const {
  return "none";
}

std::unique_ptr<const InstructionSetFeatures>
LoongArch64InstructionSetFeatures::AddFeaturesFromSplitString(
    const std::vector<std::string>& features, std::string* error_msg) const {
  // There are no optional features yet. "none" is what `GetFeatureString()` returns, for example
  // for the --instruction-set-features of dex2oat.
  for (const std::string& feature : features) {
    if (feature != "none") {
      *error_msg = android::base::StringPrintf(
          "Unknown instruction set feature: '%s'", feature.c_str());
      return nullptr;
    }
  }
  return FromBitmap(bits_);
}

}  // namespace art
