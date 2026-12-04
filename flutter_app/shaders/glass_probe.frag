#version 460 core
#include <flutter/runtime_effect.glsl>

// Coordinate-convention probe. Encodes FlutterFragCoord (scaled down by 4096)
// into the red/green channels so the Dart side can measure, once per session,
// whether this engine reports logical or raster pixels. See
// lib/core/glass/glass_coordinates.dart.
out vec4 fragColor;

void main() {
  vec2 c = FlutterFragCoord().xy;
  fragColor = vec4(clamp(c / 4096.0, 0.0, 1.0), 0.0, 1.0);
}
