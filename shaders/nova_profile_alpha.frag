#include <flutter/runtime_effect.glsl>

uniform vec2 extent;
uniform float avatar;
uniform sampler2D source;
out vec4 fragColor;

// V3.1 portrait effects sometimes carry a full-width wash baked into the
// animation. Compare premultiplied rows, not the user's underlying pixels.
void main() {
    vec2 uv = FlutterFragCoord().xy / extent;
    vec4 ink = texture(source, uv);
    if (ink.a == 0.0) {
        fragColor = ink;
        return;
    }
    if (avatar > 0.0) {
        // The inner 240/288 is the photo. Remove low-opacity colour veils
        // inside the lens, not the rim, sparks or opaque foreground shapes.
        float radius = distance(uv, vec2(0.5));
        float rim = smoothstep(0.30, 0.42, radius);
        float ornament = smoothstep(0.52, 0.78, ink.a);
        ink *= max(rim, ornament);
    }
    vec4 left = texture(source, vec2(0.005, uv.y));
    vec4 right = texture(source, vec2(0.995, uv.y));
    vec4 ground = (left + right) * 0.5;
    float agreement = 1.0 - smoothstep(0.04, 0.22, distance(left, right));
    float match = 1.0 - smoothstep(0.045, 0.22, distance(ink, ground));
    float backdrop = agreement * match * smoothstep(0.0, 0.025, ground.a);
    fragColor = ink * (1.0 - backdrop);
}
