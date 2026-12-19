#version 460 core
#include <flutter/runtime_effect.glsl>

// Impeller supplies size and the actual page behind the clipped widget.
uniform vec2 u_size;
uniform float u_progressive;
uniform sampler2D u_backdrop;
out vec4 frag_color;

vec4 sample_backdrop(vec2 point) {
  vec2 uv = clamp(point / u_size, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(u_backdrop, uv);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 half_size = u_size * 0.5;
  float radius = min(half_size.x, half_size.y);
  vec2 local = p - half_size;
  vec2 q = abs(local) - (half_size - vec2(radius));
  vec2 corner = max(q, vec2(0.0));
  float distance_to_edge = length(corner) + min(max(q.x, q.y), 0.0) - radius;
  float depth = max(0.0, -distance_to_edge);
  float rim = max(1.0, radius * 0.62);
  float lens_strength = (1.0 - smoothstep(0.0, rim, depth));
  // The concave sample offset stretches backdrop detail at the curved rim,
  // fading to a 1:1 sample in the unobscured center. The child is not filtered.
  vec2 axis = q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
  vec2 normal = (length(corner) > 0.001 ? normalize(corner) : axis) * sign(local);
  vec2 refracted = p - normal * (radius * 0.28 * lens_strength);
  vec4 center = sample_backdrop(refracted);
  // Keep optional progressive frosting intentionally light in Lens mode.
  float softness = u_progressive * smoothstep(rim * 0.3, rim * 1.5, depth) * 0.22;
  if (softness > 0.001) {
    float spread = max(1.0, radius * 0.04);
    vec2 delta = vec2(spread, spread);
    center = mix(center, (sample_backdrop(refracted - delta) +
                          sample_backdrop(refracted + delta)) * 0.5, softness);
  }
  frag_color = center;
}
