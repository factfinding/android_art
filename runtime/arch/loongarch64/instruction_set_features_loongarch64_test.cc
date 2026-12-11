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

#include <gtest/gtest.h>

namespace art HIDDEN {

TEST(LoongArch64InstructionSetFeaturesTest, DefaultVariant) {
  std::string error_msg;
  std::unique_ptr<const InstructionSetFeatures> features(
      InstructionSetFeatures::FromVariant(InstructionSet::kLoongArch64, "generic", &error_msg));

  ASSERT_NE(features, nullptr) << error_msg;
  EXPECT_EQ(features->GetInstructionSet(), InstructionSet::kLoongArch64);
  EXPECT_EQ(features->AsBitmap(), 0u);
  EXPECT_EQ(features->GetFeatureString(), "none");
}

TEST(LoongArch64InstructionSetFeaturesTest, DefaultFeatureString) {
  std::string error_msg;
  std::unique_ptr<const InstructionSetFeatures> features(
      InstructionSetFeatures::FromVariant(InstructionSet::kLoongArch64, "generic", &error_msg));
  ASSERT_NE(features, nullptr) << error_msg;

  std::unique_ptr<const InstructionSetFeatures> default_features(
      features->AddFeaturesFromString("default", &error_msg));
  ASSERT_NE(default_features, nullptr) << error_msg;
  EXPECT_TRUE(features->Equals(default_features.get()));
}

TEST(LoongArch64InstructionSetFeaturesTest, FeatureStringRoundTrip) {
  std::string error_msg;
  std::unique_ptr<const InstructionSetFeatures> features(
      InstructionSetFeatures::FromVariant(InstructionSet::kLoongArch64, "generic", &error_msg));
  ASSERT_NE(features, nullptr) << error_msg;

  std::unique_ptr<const InstructionSetFeatures> parsed(
      features->AddFeaturesFromString(features->GetFeatureString(), &error_msg));
  ASSERT_NE(parsed, nullptr) << error_msg;
  EXPECT_TRUE(features->Equals(parsed.get()));
}

TEST(LoongArch64InstructionSetFeaturesTest, UnknownFeature) {
  std::string error_msg;
  std::unique_ptr<const InstructionSetFeatures> features(
      InstructionSetFeatures::FromVariant(InstructionSet::kLoongArch64, "generic", &error_msg));
  ASSERT_NE(features, nullptr) << error_msg;

  EXPECT_EQ(features->AddFeaturesFromString("lsx", &error_msg), nullptr);
  EXPECT_EQ(error_msg, "Unknown instruction set feature: 'lsx'");
}

}  // namespace art
