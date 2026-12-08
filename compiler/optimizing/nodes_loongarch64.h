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

#ifndef ART_COMPILER_OPTIMIZING_NODES_LOONGARCH64_H_
#define ART_COMPILER_OPTIMIZING_NODES_LOONGARCH64_H_

namespace art HIDDEN {

// Calculates `(left << distance) + right` (ALSL.W or ALSL.D).
class HLoongArch64ShiftAdd final : public HBinaryOperation {
 public:
  static constexpr uint32_t kMaxDistance = 4u;

  HLoongArch64ShiftAdd(DataType::Type type,
                       HInstruction* left,
                       HInstruction* right,
                       uint32_t distance,
                       uint32_t dex_pc = kNoDexPc)
      : HBinaryOperation(
            kLoongArch64ShiftAdd, type, left, right, SideEffects::None(), dex_pc) {
    DCHECK(type == DataType::Type::kInt32 || type == DataType::Type::kInt64) << type;
    DCHECK_GE(distance, 1u);
    DCHECK_LE(distance, kMaxDistance);

    SetPackedField<DistanceField>(distance);
  }

  uint32_t GetDistance() const { return GetPackedField<DistanceField>(); }

  bool InstructionDataEquals(const HInstruction* other) const override {
    return GetPackedFields() == other->AsLoongArch64ShiftAdd()->GetPackedFields();
  }

  HConstant* Evaluate(HIntConstant* x, HIntConstant* y) const override {
    const uint32_t value = static_cast<uint32_t>(y->GetValue()) +
                           (static_cast<uint32_t>(x->GetValue()) << GetDistance());
    return GetBlock()->GetGraph()->GetIntConstant(static_cast<int32_t>(value));
  }

  HConstant* Evaluate(HLongConstant* x, HLongConstant* y) const override {
    const uint64_t value = static_cast<uint64_t>(y->GetValue()) +
                           (static_cast<uint64_t>(x->GetValue()) << GetDistance());
    return GetBlock()->GetGraph()->GetLongConstant(static_cast<int64_t>(value));
  }

  DECLARE_INSTRUCTION(LoongArch64ShiftAdd);

 protected:
  DEFAULT_COPY_CONSTRUCTOR(LoongArch64ShiftAdd);

 private:
  static constexpr size_t kFieldDistance = kNumberOfGenericPackedBits;
  static constexpr size_t kFieldDistanceSize = MinimumBitsToStore(kMaxDistance);
  static constexpr size_t kNumberOfLoongArch64ShiftAddPackedBits =
      kFieldDistance + kFieldDistanceSize;
  static_assert(kNumberOfLoongArch64ShiftAddPackedBits <= kMaxNumberOfPackedBits,
                "Too many packed fields.");
  using DistanceField = BitField<uint32_t, kFieldDistance, kFieldDistanceSize>;
};

}  // namespace art

#endif  // ART_COMPILER_OPTIMIZING_NODES_LOONGARCH64_H_
