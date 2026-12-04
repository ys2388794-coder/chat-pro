#version 460 core
#include <flutter/runtime_effect.glsl>

// Chat Pro liquid glass — ported from the verified reference implementation
// (v2) and extended with three integration guards:
//
//  * uCoordScale converts FlutterFragCoord pixels into logical surface pixels.
//    Skia reports logical pixels (scale 1.0); some Impeller versions report
//    raster pixels (scale 1 / devicePixelRatio). The Dart side measures this
//    once per session (see glass_coordinates.dart) and defaults to 1.0 if the
//    measurement is inconclusive, so the shape can never silently clip.
//  * uSmooth widens the backdrop taps with a triangular 3-tap kernel, which
//    removes the stair-stepping caused by the low-resolution backdrop capture.
//  * uEdgeContrast slightly darkens the refracting band so the glass silhouette
//    keeps local contrast on similarly-toned app backgrounds (readability pass).
//
// Uniform order must stay in sync with LiquidGlassShader.writeUniforms().

uniform vec2 uSize;          // surface size (logical px)
uniform vec2 uOrigin;        // surface top-left inside the backdrop (logical px)
uniform vec2 uBackdropSize;  // backdrop size (logical px)
uniform float uRadius;       // corner radius
uniform float uThickness;    // refraction thickness (edge band width)
uniform float uLensing;      // edge lensing strength
uniform float uMagnify;      // interior magnification (0 = none)
uniform float uSpecular;     // specular intensity
uniform float uShininess;    // specular sharpness
uniform float uDispersion;   // chromatic dispersion at the edge
uniform vec2 uLight;         // light direction (x,y), normalised
uniform vec4 uTint;          // rgb + strength of body tint
uniform vec4 uRim;           // rgb + strength of fresnel rim
uniform float uCoordScale;   // FlutterFragCoord units -> logical px
uniform float uSmooth;       // backdrop tap smoothing (logical px)
uniform float uEdgeContrast; // 0..1 rim-band contrast aid
uniform sampler2D uBackdrop;

out vec4 fragColor;

const float kDispersionScale = 4096.0;

float sdRoundRect(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - halfSize + vec2(r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec3 tap(vec2 uv) {
  return texture(uBackdrop, clamp(uv, vec2(0.0015), vec2(0.9985))).rgb;
}

// Refracts the captured backdrop. `dir` is the (normalised) direction the edge
// bends content along, `disp` how far (logical px).
vec3 sampleBackdrop(vec2 pos, vec2 dir, float disp) {
  vec2 base = (uOrigin + pos) / uBackdropSize;
  vec2 off = dir * disp / uBackdropSize;
  vec2 smoothUv = dir * (uSmooth / uBackdropSize);

  vec2 uv = base + off;
  vec3 col = tap(uv);
  if (uSmooth > 0.0) {
    // Triangular kernel along the bending direction: hides the stair-stepped
    // edges of the low-res RepaintBoundary capture without a real blur pass.
    vec3 a = tap(uv - smoothUv);
    vec3 b = tap(uv + smoothUv);
    col = col * 0.5 + (a + b) * 0.25;
  }
  if (uDispersion > 0.0) {
    // Chromatic splitting only on the strongest bends, strongest at the rim.
    vec3 hot = tap(base + off * (1.0 + uDispersion));
    vec3 cold = tap(base + off * (1.0 - uDispersion));
    col.r = hot.r;
    col.b = cold.b;
  }
  return col;
}

void main() {
  vec2 pos = FlutterFragCoord().xy * uCoordScale;
  vec2 halfSize = uSize * 0.5;
  vec2 p = pos - halfSize;
  float rad = min(uRadius, min(halfSize.x, halfSize.y));
  float d = sdRoundRect(p, halfSize, rad);

  // 1 logical px anti-aliased coverage.
  float alpha = clamp(0.5 - d, 0.0, 1.0);

  // Outward normal of the shape from the SDF gradient.
  vec2 e = vec2(0.75, 0.0);
  vec2 grad = vec2(
      sdRoundRect(p + e.xy, halfSize, rad) - sdRoundRect(p - e.xy, halfSize, rad),
      sdRoundRect(p + e.yx, halfSize, rad) - sdRoundRect(p - e.yx, halfSize, rad));
  vec2 n2 = length(grad) > 1e-4 ? normalize(grad) : vec2(0.0);

  // Convex lens profile: the surface height follows a circular arc across the
  // refracting band (thickness), flat in the middle.
  float depth = max(-d, 0.0);
  float s = clamp(depth / max(uThickness, 1.0), 0.0, 1.0);
  float inv = 1.0 - s;
  float height = sqrt(max(1.0 - inv * inv, 0.0));
  float slope = inv / max(sqrt(max(1.0 - inv * inv, 1e-3)), 0.05);
  slope = min(slope, 4.0) * (s < 1.0 ? 1.0 : 0.0);

  // Refraction: edge pixels pull content from inside the shape (lensing); the
  // interior is gently magnified toward the centre.
  float edgeBend = pow(inv, 2.0) * uLensing * uThickness;
  vec2 magShift = (-p) * uMagnify * height;
  vec3 col = sampleBackdrop(pos + magShift, -n2, edgeBend);

  // Body tint: dense in the middle for readable text, thinner at the lensing
  // edge so the refraction still shows.
  col = mix(col, uTint.rgb, uTint.a * mix(0.5, 1.0, height));

  // Contrast aid on the refracting band (keeps the rim readable over a
  // same-toned app background).
  float band = smoothstep(1.0, 0.0, s) * uEdgeContrast;
  col *= 1.0 - 0.22 * band;

  // 3D normal for lighting.
  vec3 N = normalize(vec3(n2 * slope * 0.9, 1.0));
  vec3 L = normalize(vec3(uLight, 0.55));
  vec3 V = vec3(0.0, 0.0, 1.0);
  vec3 H = normalize(L + V);
  float edgeMask = smoothstep(1.0, 0.0, s);
  float spec = pow(max(dot(N, H), 0.0), uShininess) * uSpecular * edgeMask;
  // Opposite-side secondary highlight, weaker, as in real glass.
  vec3 L2 = normalize(vec3(-uLight, 0.55));
  vec3 H2 = normalize(L2 + V);
  float spec2 = pow(max(dot(N, H2), 0.0), uShininess) * uSpecular * 0.55 * edgeMask;

  float fres = pow(1.0 - N.z, 2.5) * uRim.a;
  col += vec3(spec + spec2);
  col = mix(col, uRim.rgb, clamp(fres, 0.0, 1.0));
  // Thin crisp rim line right at the boundary.
  float rimLine = smoothstep(1.6, 0.0, depth) * 0.22 * uRim.a;
  col += uRim.rgb * rimLine;

  fragColor = alpha <= 0.0 ? vec4(0.0) : vec4(clamp(col, 0.0, 1.0) * alpha, alpha);
}
