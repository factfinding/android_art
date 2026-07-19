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

#include <cstdlib>

// LoongArch64 currently uses the switch interpreter. These symbols satisfy
// nterp.cc's common metadata references but must never be executed while
// IsNterpSupported() is false for this ISA.
extern "C" [[noreturn]] void ExecuteNterpImpl() { std::abort(); }
extern "C" [[noreturn]] void EndExecuteNterpImpl() { std::abort(); }
extern "C" [[noreturn]] void ExecuteNterpWithClinitImpl() { std::abort(); }
extern "C" [[noreturn]] void EndExecuteNterpWithClinitImpl() { std::abort(); }

extern "C" {
void* artNterpAsmInstructionStart[1] = {};
void* artNterpAsmInstructionEnd[1] = {};
}
