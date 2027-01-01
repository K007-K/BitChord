// SCNet analysis and per-deck streaming mixer for the BitChord audio tap.
#pragma once
#include <stdint.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
// Worker only. Planar 44.1 kHz stereo -> [4,2049,338].
bool bc_stem_input(const float *left, const float *right, int count, float *input, float *mean, float *sigma);
// Exact sample count, stereo, four IEEE binary16 samples per channel in SCNet order.
bool bc_stem_synthesize(const float *output, float mean, float sigma, int samples, uint16_t *stems);
typedef struct BCStemMixer BCStemMixer;
BCStemMixer *bc_stem_create(void);
void bc_stem_destroy(BCStemMixer *mixer);
// Render thread only. All pointers are borrowed. Supply either vocal shares or stem samples, never both.
void bc_stem_reset(BCStemMixer *mixer);
// With enabled=false, ramp out to live input. Returns the current delay in source buffer frames.
double bc_stem_process(BCStemMixer *mixer, float *left, float *right, int stride, int count,
                     double rate, double start, double secondsPerFrame,
                     const uint8_t *shares, int frames,
                     const uint16_t *stems, int samples, const float *levels, bool enabled);
#ifdef __cplusplus
}
#endif
