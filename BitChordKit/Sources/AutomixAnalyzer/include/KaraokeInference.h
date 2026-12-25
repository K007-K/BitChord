// Worker-only ONNX session with bounded buffer lifetimes for both Karaoke modes.
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct BCKaraokeSession BCKaraokeSession;
BCKaraokeSession *bc_karaoke_open(const char *path, bool vocalsOnly);
void bc_karaoke_close(BCKaraokeSession *session);
// The caller owns the input. The returned float data lives until bc_karaoke_clear.
const float *bc_karaoke_run(BCKaraokeSession *session, float *input, size_t count);
void bc_karaoke_clear(BCKaraokeSession *session);
// Convert open-unmix's [2, bins, columns] magnitudes to the mixer's frame-major shares.
bool bc_vocal_shares(const float *input, const float *output, int columns, int frames, uint8_t *shares);
#ifdef __cplusplus
}
#endif
