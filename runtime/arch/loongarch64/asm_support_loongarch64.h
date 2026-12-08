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

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_H_
#define ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_H_

#include "asm_support.h"
#include "entrypoints/entrypoint_asm_constants.h"

// All ART quick frames retain 16-byte stack alignment.
#define FRAME_SIZE_SAVE_REFS_ONLY        96
#define FRAME_SIZE_SAVE_ARGS_ONLY         128
#define FRAME_SIZE_SAVE_ALL_CALLEE_SAVES 160
#define FRAME_SIZE_SAVE_REFS_AND_ARGS    208
#define FRAME_SIZE_SAVE_EVERYTHING       480
#define SAVE_EVERYTHING_FRAME_OFFSET_FA0 8
#define SAVE_EVERYTHING_FRAME_OFFSET_A0  264

// Nterp spills the same registers as the all-callee-saves frame, without the
// ArtMethod* and padding slots: fs0-fs7, fp, s0-s7 and ra.
#define NTERP_SIZE_SAVE_CALLEE_SAVES     144

// Native-ABI argument save area: a0-a7 followed by fa0-fa7.
#define ALL_ARGS_SIZE                    128

// Context::gprs_ has 33 64-bit slots (r0-r31 and PC); fprs_ has 32.
#define LOONGARCH64_LONG_JUMP_GPRS_SIZE 264
#define LOONGARCH64_LONG_JUMP_FPRS_SIZE 256
#define LOONGARCH64_LONG_JUMP_CONTEXT_SIZE \
  (LOONGARCH64_LONG_JUMP_GPRS_SIZE + LOONGARCH64_LONG_JUMP_FPRS_SIZE)

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_H_
