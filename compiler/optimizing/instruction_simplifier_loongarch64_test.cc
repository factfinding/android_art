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

#include "instruction_simplifier_loongarch64.h"

#include <gtest/gtest.h>

#include "base/globals.h"
#include "optimizing/nodes.h"
#include "optimizing_unit_test.h"

namespace art HIDDEN {
namespace loongarch64 {

class InstructionSimplifierLoongArch64Test : public OptimizingUnitTest {
 protected:
  // Add `param1 + (param0 << distance)` for the distances 0 to 5 and check which are replaced.
  void TestShiftAdd(DataType::Type type) {
    HBasicBlock* block = InitEntryMainExitGraphWithReturnVoid();
    graph_->BuildDominatorTree();

    HInstruction* param0 = MakeParam(type);
    HInstruction* param1 = MakeParam(type);
    HInstruction* add[6];
    for (int32_t distance = 0; distance != 6; ++distance) {
      HInstruction* shl = MakeBinOp<HShl>(block, type, param0, graph_->GetIntConstant(distance));
      add[distance] = MakeBinOp<HAdd>(block, type, param1, shl);
    }

    InstructionSimplifierLoongArch64 simplifier(graph_, /*stats=*/ nullptr);
    simplifier.Run();

    for (int32_t distance = 0; distance != 6; ++distance) {
      bool replaced = distance >= 1 && distance <= 4;
      EXPECT_EQ(replaced, add[distance]->GetBlock() == nullptr) << type << " " << distance;
    }
  }
};

TEST_F(InstructionSimplifierLoongArch64Test, SimplifyShiftAddInt64) {
  TestShiftAdd(DataType::Type::kInt64);
}

TEST_F(InstructionSimplifierLoongArch64Test, SimplifyShiftAddInt32) {
  TestShiftAdd(DataType::Type::kInt32);
}

TEST_F(InstructionSimplifierLoongArch64Test, SimplifyShiftAddReusedShift) {
  HBasicBlock* block = InitEntryMainExitGraphWithReturnVoid();
  graph_->BuildDominatorTree();

  HInstruction* param0 = MakeParam(DataType::Type::kInt64);
  HInstruction* param1 = MakeParam(DataType::Type::kInt64);
  HInstruction* param2 = MakeParam(DataType::Type::kInt64);
  HInstruction* param3 = MakeParam(DataType::Type::kInt64);
  HInstruction* c1 = graph_->GetIntConstant(1);

  HInstruction* shl1 = MakeBinOp<HShl>(block, DataType::Type::kInt64, param0, c1);
  HInstruction* add1 = MakeBinOp<HAdd>(block, DataType::Type::kInt64, param1, shl1);
  HInstruction* add2 = MakeBinOp<HAdd>(block, DataType::Type::kInt64, param2, shl1);
  HInstruction* add3 = MakeBinOp<HAdd>(block, DataType::Type::kInt64, param3, shl1);

  InstructionSimplifierLoongArch64 simplifier(graph_, /*stats=*/ nullptr);
  simplifier.Run();

  EXPECT_TRUE(shl1->GetBlock() == nullptr);
  EXPECT_TRUE(add1->GetBlock() == nullptr);
  EXPECT_TRUE(add2->GetBlock() == nullptr);
  EXPECT_TRUE(add3->GetBlock() == nullptr);
}

}  // namespace loongarch64
}  // namespace art
