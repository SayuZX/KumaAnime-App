#include <flutter/runtime_effect.glsl>

uniform vec2 extent;
uniform float avatar;
uniform sampler2D source;
out vec4 fragColor;

// V3.1 portrait effects sometimes carry a full-width wash baked into the
// animation. Compare premultiplied rows, not the user's underlying pixels.
vec4 foreground(vec2 uv, vec4 ink) {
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
    if (avatar == 0.0) {
        // Corner ornaments often touch BOTH edges. The less opaque of two
        // samples per side is the backdrop, not the ornament (e.g. ACE).
        vec4 insetLeft = texture(source, vec2(0.108, uv.y));
        vec4 insetRight = texture(source, vec2(0.892, uv.y));
        if (insetLeft.a < left.a) left = insetLeft;
        if (insetRight.a < right.a) right = insetRight;
    }
    vec4 ground = (left + right) * 0.5;
    float agreement = 1.0 - smoothstep(0.05, 0.25, distance(left, right));
    float match = 1.0 - smoothstep(0.07, 0.22, distance(ink, ground));
    float backdrop = agreement * match * smoothstep(0.0, 0.025, ground.a);
    return ink * (1.0 - backdrop);
}

void main() {
    vec2 uv = FlutterFragCoord().xy / extent;
    vec4 ink = texture(source, uv);
    // Mask in texture coordinates, without a saveLayer for every list row.
    fragColor = avatar < 0.0
        ? ink * (0.72 * smoothstep(0.04, 1.0, uv.x))
        : foreground(uv, ink);
}
