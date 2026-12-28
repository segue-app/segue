#version 460 core

// Liquid Glass: what lies behind a pane, already blurred, seen through a
// slab of glass whose rounded edge bends the light. Near the rim the
// picture is pulled in from further inside, as a lens edge would, with a
// trace of colour fringing, and the rim itself catches a little light.

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;      // size of the input, set by the engine
uniform vec4 uRect;      // the pane on the input, physical pixels: x y w h
uniform float uRadius;   // its corner radius, physical pixels
uniform float uBand;     // how far in from the rim the glass bends
uniform float uStrength; // how far the rim pulls the picture, pixels
uniform sampler2D uTex;

out vec4 fragColor;

float rounded(vec2 q, vec2 hs, float r) {
  vec2 d = abs(q) - (hs - r);
  return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

vec4 sampleAt(vec2 p) {
  vec2 uv = clamp(p / uSize, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTex, uv);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  // The input is either the pane alone or the whole layer behind it.
  bool alone = abs(uSize.x - uRect.z) < 2.0 && abs(uSize.y - uRect.w) < 2.0;
  vec2 origin = alone ? vec2(0.0) : uRect.xy;
  vec2 hs = uRect.zw * 0.5;
  vec2 q = p - origin - hs;
  float r = min(uRadius, min(hs.x, hs.y));
  float d = rounded(q, hs, r);
  if (d > 0.0) {
    fragColor = sampleAt(p);
    return;
  }
  // Outward normal of the rim, from the distance field.
  vec2 e = vec2(1.0, 0.0);
  vec2 n = vec2(
    rounded(q + e.xy, hs, r) - rounded(q - e.xy, hs, r),
    rounded(q + e.yx, hs, r) - rounded(q - e.yx, hs, r));
  n = n / max(length(n), 1e-4);
  // 1 on the rim, 0 once the band is crossed; the bend grows steeply
  // towards the rim like the curve of a polished edge.
  float t = clamp(1.0 + d / uBand, 0.0, 1.0);
  float bend = t * t * t * uStrength;
  vec2 off = -n * bend;
  vec4 c;
  c.r = sampleAt(p + off * 1.12).r;
  c.g = sampleAt(p + off).g;
  c.b = sampleAt(p + off * 0.88).b;
  c.a = sampleAt(p + off).a;
  // The rim gathers light.
  c.rgb += vec3(0.10) * t * t * t * t;
  fragColor = c;
}
