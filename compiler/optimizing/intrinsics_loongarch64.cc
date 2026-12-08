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

#include "intrinsics_loongarch64.h"

#include "code_generator_loongarch64.h"
#include "optimizing/locations.h"

namespace art HIDDEN {
namespace loongarch64 {

#define __ assembler->

bool IntrinsicLocationsBuilderLOONGARCH64::TryDispatch(HInvoke* invoke) {
  Dispatch(invoke);
  LocationSummary* res = invoke->GetLocations();
  if (res == nullptr) {
    return false;
  }
  return res->Intrinsified();
}

LoongArch64Assembler* IntrinsicCodeGeneratorLOONGARCH64::GetAssembler() {
  return codegen_->GetAssembler();
}

static void CreateFPToIntLocations(ArenaAllocator* allocator, HInvoke* invoke) {
  LocationSummary* locations = LocationSummary::CreateNoCall(allocator, invoke, kIntrinsified);
  locations->SetInAt(0, Location::RequiresFpuRegister());
  locations->SetOut(Location::RequiresRegister());
}

static void CreateIntToFPLocations(ArenaAllocator* allocator, HInvoke* invoke) {
  LocationSummary* locations = LocationSummary::CreateNoCall(allocator, invoke, kIntrinsified);
  locations->SetInAt(0, Location::RequiresRegister());
  locations->SetOut(Location::RequiresFpuRegister());
}

void IntrinsicLocationsBuilderLOONGARCH64::VisitDoubleDoubleToRawLongBits(HInvoke* invoke) {
  CreateFPToIntLocations(allocator_, invoke);
}

void IntrinsicCodeGeneratorLOONGARCH64::VisitDoubleDoubleToRawLongBits(HInvoke* invoke) {
  LocationSummary* locations = invoke->GetLocations();
  LoongArch64Assembler* assembler = GetAssembler();
  __ Movfr2grD(locations->Out().AsRegister<XRegister>(),
               locations->InAt(0).AsFpuRegister<FRegister>());
}

void IntrinsicLocationsBuilderLOONGARCH64::VisitDoubleLongBitsToDouble(HInvoke* invoke) {
  CreateIntToFPLocations(allocator_, invoke);
}

void IntrinsicCodeGeneratorLOONGARCH64::VisitDoubleLongBitsToDouble(HInvoke* invoke) {
  LocationSummary* locations = invoke->GetLocations();
  LoongArch64Assembler* assembler = GetAssembler();
  __ Movgr2frD(locations->Out().AsFpuRegister<FRegister>(),
               locations->InAt(0).AsRegister<XRegister>());
}

void IntrinsicLocationsBuilderLOONGARCH64::VisitFloatFloatToRawIntBits(HInvoke* invoke) {
  CreateFPToIntLocations(allocator_, invoke);
}

void IntrinsicCodeGeneratorLOONGARCH64::VisitFloatFloatToRawIntBits(HInvoke* invoke) {
  LocationSummary* locations = invoke->GetLocations();
  LoongArch64Assembler* assembler = GetAssembler();
  __ Movfr2grS(locations->Out().AsRegister<XRegister>(),
               locations->InAt(0).AsFpuRegister<FRegister>());
}

void IntrinsicLocationsBuilderLOONGARCH64::VisitFloatIntBitsToFloat(HInvoke* invoke) {
  CreateIntToFPLocations(allocator_, invoke);
}

void IntrinsicCodeGeneratorLOONGARCH64::VisitFloatIntBitsToFloat(HInvoke* invoke) {
  LocationSummary* locations = invoke->GetLocations();
  LoongArch64Assembler* assembler = GetAssembler();
  __ Movgr2frW(locations->Out().AsFpuRegister<FRegister>(),
               locations->InAt(0).AsRegister<XRegister>());
}

#define MARK_UNIMPLEMENTED(Name) UNIMPLEMENTED_INTRINSIC(LOONGARCH64, Name)
UNIMPLEMENTED_INTRINSIC_LIST_LOONGARCH64(MARK_UNIMPLEMENTED);
#undef MARK_UNIMPLEMENTED

UNREACHABLE_INTRINSICS(LOONGARCH64)

}  // namespace loongarch64
}  // namespace art
