#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// One stream owns the processor. Create/dispose outside the render callback.
// Configuration has a single producer; processing and reset have one consumer.
typedef struct NovaSpatial NovaSpatial;
NovaSpatial *nova_spatial_create(int sample_rate, int channels);
void nova_spatial_destroy(NovaSpatial *stream);
// intensity, width, room, reverb, azimuth (deg), distance (m), gain (dB), profile.
// Zero intensity bypasses all stages. Values are copied before this returns.
void nova_spatial_set(NovaSpatial *stream, const float values[8]);
void nova_spatial_flush(NovaSpatial *stream);
// In-place interleaved stereo. 1: wet frames, 0: original, -1: overload bypass.
int nova_spatial_float(NovaSpatial *stream, float *samples, int frames);
int nova_spatial_i16(NovaSpatial *stream, int16_t *samples, int frames);
void nova_spatial_overload(NovaSpatial *stream);

#ifdef __cplusplus
}
#endif
