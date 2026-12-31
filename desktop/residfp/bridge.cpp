// SPDX-License-Identifier: GPL-2.0-or-later
// One PAL chip per WebAssembly instance. The caller supplies Turbo56K
// register writes, never executable music data or addresses in Wasm memory.
#include "SID.h"
#include <cstdint>

namespace {
constexpr int frame = 44100 / 50;
int16_t samples[frame];
int used = 0;
reSIDfp::SID* chip = nullptr;
}

extern "C" {
void sid_start() {
    if (!chip) {
        chip = new reSIDfp::SID();
        chip->setNoiseLevel(0); // Digital output, no additional analog hiss.
        chip->setSamplingParameters(985248.0, reSIDfp::RESAMPLE, 44100.0);
    }
    chip->reset();
    used = 0;
    // The physical terminal leaves the SID at full volume. Init-only
    // writes to D418 can be absent from a differential register stream.
    chip->write(24, 15);
    // Settle the modeled output filter before the first audible frame.
    for (int i = 0; i < 15; ++i) chip->clock(samples, frame);
}

void sid_write(unsigned reg, uint8_t value) {
    if (reg > 24) return;
    chip->write(reg, value);
    // Separate gate-off and gate-on writes. These gaps are estimates
    // because Turbo56K sends one bitmap per tick without cycle offsets.
    if (used < frame) used += chip->clock(12u, samples + used);
}

const int16_t* sid_frame() {
    if (used < frame) chip->clock(samples + used, frame - used);
    used = 0;
    return samples;
}
}
