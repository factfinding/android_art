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

#include "fault_handler.h"

#include <sys/ucontext.h>

#include "arch/instruction_set.h"
#include "base/logging.h"

extern "C" void art_quick_throw_stack_overflow();
extern "C" void art_quick_throw_null_pointer_exception_from_signal();

namespace art HIDDEN {

static constexpr size_t kLoongArchRa = 1;
static constexpr size_t kLoongArchSp = 3;

uintptr_t FaultManager::GetFaultPc(siginfo_t*, void* context) {
  ucontext_t* uc = reinterpret_cast<ucontext_t*>(context);
  if (uc->uc_mcontext.sc_regs[kLoongArchSp] == 0u) {
    VLOG(signals) << "Missing SP";
    return 0u;
  }
  return uc->uc_mcontext.sc_pc;
}

uintptr_t FaultManager::GetFaultSp(void* context) {
  return reinterpret_cast<ucontext_t*>(context)->uc_mcontext.sc_regs[kLoongArchSp];
}

bool NullPointerHandler::Action([[maybe_unused]] int sig, siginfo_t* info, void* context) {
  const uintptr_t fault_address = reinterpret_cast<uintptr_t>(info->si_addr);
  if (!IsValidFaultAddress(fault_address)) {
    return false;
  }
  ucontext_t* uc = reinterpret_cast<ucontext_t*>(context);
  auto& mc = uc->uc_mcontext;
  ArtMethod** sp = reinterpret_cast<ArtMethod**>(mc.sc_regs[kLoongArchSp]);
  if (!IsValidMethod(*sp)) {
    return false;
  }
  // Base LoongArch instructions are fixed-width 32-bit instructions.
  const uintptr_t return_pc = mc.sc_pc + 4u;
  if (!IsValidReturnPc(sp, return_pc)) {
    return false;
  }
  mc.sc_regs[kLoongArchSp] -= sizeof(uintptr_t);
  *reinterpret_cast<uintptr_t*>(mc.sc_regs[kLoongArchSp]) = return_pc;
  mc.sc_regs[kLoongArchRa] = fault_address;
  mc.sc_pc = reinterpret_cast<uintptr_t>(art_quick_throw_null_pointer_exception_from_signal);
  return true;
}

bool SuspensionHandler::Action(int, siginfo_t*, void*) {
  LOG(FATAL) << "SuspensionHandler::Action is not implemented for LoongArch64";
  return false;
}

bool StackOverflowHandler::Action([[maybe_unused]] int sig, siginfo_t* info, void* context) {
  ucontext_t* uc = reinterpret_cast<ucontext_t*>(context);
  auto& mc = uc->uc_mcontext;
  const uintptr_t sp = mc.sc_regs[kLoongArchSp];
  const uintptr_t fault_addr = reinterpret_cast<uintptr_t>(info->si_addr);
  const uintptr_t overflow_addr =
      sp - GetStackOverflowReservedBytes(InstructionSet::kLoongArch64);
  if (fault_addr != overflow_addr) {
    return false;
  }
  mc.sc_pc = reinterpret_cast<uintptr_t>(art_quick_throw_stack_overflow);
  return true;
}

}  // namespace art
