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

#include "instruction_simplifier.h"
#include "nodes.h"

namespace art HIDDEN {

namespace loongarch64 {

class InstructionSimplifierLoongArch64Visitor final
    : public CRTPGraphVisitor<InstructionSimplifierLoongArch64Visitor> {
 public:
  InstructionSimplifierLoongArch64Visitor(HGraph* graph, OptimizingCompilerStats* stats)
      : CRTPGraphVisitor(graph), stats_(stats) {}

 private:
  void RecordSimplification() {
    MaybeRecordStat(stats_, MethodCompilationStat::kInstructionSimplificationsArch);
  }

  // Replace an Add of a Shl with a distance from 1 to 4 with LoongArch64ShiftAdd.
  bool TryReplaceAddShlWithShiftAdd(HAdd* add, HShl* shl, HInstruction* add_other_input) {
    DCHECK_EQ(add->GetType(), shl->GetType()) << "Add must have the same type as the input";

    // The bytecode does not permit the shift distance to come from a wide variable.
    DCHECK_EQ(shl->GetRight()->IsConstant(), shl->GetRight()->IsIntConstant());
    if (!shl->GetRight()->IsIntConstant()) {
      return false;
    }

    const int32_t distance = shl->GetRight()->AsIntConstant()->GetValue();
    if (distance < 1 || distance > static_cast<int32_t>(HLoongArch64ShiftAdd::kMaxDistance)) {
      return false;
    }

    // If the HAdd to replace has both inputs the same HShl, then don't perform the optimization.
    // The shift is needed only once, so the replacement would not save an instruction.
    if (shl == add_other_input) {
      return false;
    }

    HLoongArch64ShiftAdd* shift_add = new (GetGraph()->GetAllocator())
        HLoongArch64ShiftAdd(add->GetType(), shl->GetLeft(), add_other_input, distance);

    add->GetBlock()->ReplaceAndRemoveInstructionWith(add, shift_add);

    if (!shl->HasUses()) {
      shl->GetBlock()->RemoveInstruction(shl);
    }

    return true;
  }

  // Replace code looking like
  //    SHL tmp, a, 1 or 2 or 3 or 4
  //    ADD dst, tmp, b
  // with
  //    LoongArch64ShiftAdd dst, a, b
  void VisitAdd(HAdd* add) {
    HInstruction* left = add->GetLeft();
    HInstruction* right = add->GetRight();
    if ((left->IsShl() && TryReplaceAddShlWithShiftAdd(add, left->AsShl(), right)) ||
        (right->IsShl() && TryReplaceAddShlWithShiftAdd(add, right->AsShl(), left))) {
      RecordSimplification();
    }
  }

  // Merge a negated input of And (ANDN) and Or (ORN). There is no XNOR instruction.
  void VisitAnd(HAnd* instruction) {
    if (TryMergeNegatedInput(instruction)) {
      RecordSimplification();
    }
  }

  void VisitOr(HOr* instruction) {
    if (TryMergeNegatedInput(instruction)) {
      RecordSimplification();
    }
  }

  void VisitSub(HSub* instruction) {
    if (TryMergeWithAnd(instruction)) {
      RecordSimplification();
    }
  }

  OptimizingCompilerStats* stats_ = nullptr;

  template <typename T> friend class art::CRTPGraphVisitor;
};

bool InstructionSimplifierLoongArch64::Run() {
  auto visitor = InstructionSimplifierLoongArch64Visitor(graph_, stats_);
  visitor.VisitReversePostOrder();
  return true;
}

}  // namespace loongarch64
}  // namespace art
