# Liquid glass in Chat Pro

Real refraction, not a blur. The bottom navigation pill and the message
input/send bar are drawn by a runtime fragment program (`shaders/liquid_glass.frag`)
that samples a captured copy of what is behind them and bends it:

* **edge lensing** — pixels inside the `thickness` band are pulled along the
  shape's normal, as a thick glass rim does;
* **interior magnification** — the middle drifts slightly toward the centre;
* **specular highlights** — one strong and one weaker opposite-side highlight
  are computed from the lens slope, so they follow the shape's edge;
* **chromatic dispersion** — optional, full tier only, strongest at the rim.

Nothing else in the app uses glass. Chat tiles, message bubbles and modals stay
flat Material 3, and the app background/theme is unchanged.

## Files

| Path | Purpose |
| --- | --- |
| `flutter_app/shaders/liquid_glass.frag` | The refraction shader (lensing, magnification, specular, dispersion). |
| `flutter_app/shaders/glass_probe.frag` | One-shot `FlutterFragCoord()` convention probe (Impeller guard). |
| `lib/core/glass/glass_tokens.dart` | Shared light/dark optical tokens (thickness, lensing, magnify, specular, shininess, dispersion, light, tint, rim, flat colours). |
| `lib/core/glass/glass_tier.dart` | Quality tiers + `GlassController` + fps/capture-budget monitor. |
| `lib/core/glass/glass_backdrop.dart` | Captures the backdrop (`GlassBackdropScope`) at tier-appropriate rate/resolution. |
| `lib/core/glass/liquid_glass_surface.dart` | `LiquidGlassSurface` widget + the uniform writer (single source of truth for the uniform block). |
| `lib/core/glass/static_glass_cache.dart` | Pre-rendered glass textures for the lowest tier (baked *with the shader*). |
| `lib/core/glass/glass_widgets.dart` | `GlassNavPill`, `GlassInputBar`. |
| `lib/core/glass/glass_settings.dart` | Riverpod controller + persistence of the tier and the "Reduce visual effects" switch. |
| `lib/core/glass/glass_coordinates.dart` | Measures the engine's `FlutterFragCoord` convention. |

Wiring: `AppTheme` registers `GlassTokens` as a `ThemeExtension`, the
navigation shell hosts `GlassBackdropScope` (pill as overlay), and `ChatScreen`
hosts it for the composer.

## Quality tiers

| Tier | Backdrop capture | Dispersion | Static texture |
| --- | --- | --- | --- |
| `full` | every frame @ 0.6x | yes | no |
| `reduced` | every 3rd frame @ 0.35x | no | no |
| `staticTexture` | none (baked once) | n/a | yes |

All three tiers are refraction. If the shader cannot load at all the app drops
straight to `staticTexture`, which bakes the *same* shader over a synthetic
backdrop (and falls back to a hand-drawn optical bake only if fragment programs
are unavailable), so there is never a plain blur or a flat tint.

`GlassPerformanceMonitor` watches `SchedulerBinding` frame timings and the
capture budget (5 ms/frame average) and steps the tier down when the 60 fps
budget is missed. It only ever steps down; the user can raise it again in
Settings → Appearance → *Liquid glass quality*.

## Settings

* **Reduce visual effects** — swaps every glass surface to flat Material 3.
* **Liquid glass quality** — manual tier override (visible only when effects
  are on), so a dropped tier can be restored.

Both are stored in the existing `app_settings` table (`reduce_visual_effects`,
`glass_tier`) and restored during bootstrap before the first glass frame.

## Known limits (honest list)

1. **Impeller / `FlutterFragCoord`** — the shader was validated against Skia's
   convention (logical pixels). `glass_probe.frag` measures the convention at
   runtime and rescales, defaulting to logical pixels when inconclusive, so the
   shape cannot mis-scale. **Still needs a real-device check on Android/iOS
   (Impeller) and on Web.**
2. **60 fps on mid-range hardware is not measured.** The tier ladder and the
   monitor are the safeguard, not a proven result. Measure with a release build
   on the target device.
3. **Backdrop resolution** — the backdrop is a `RepaintBoundary.toImage` at
   0.6x/0.35x, which stair-steps the *content* seen through the lens. Mitigated
   by a triangular 3-tap kernel in the shader (`uSmooth`, sized to one captured
   texel) plus a slight rim contrast; a higher capture ratio would remove the
   rest but costs bandwidth.
4. **Text contrast** — the body tint is ~92% opaque and the rim band gets a
   contrast lift (`uEdgeContrast`) so labels sit on a nearly solid surface while
   the edge still refracts. Verified as tokens/unit tests; still worth a manual
   contrast pass on device.

## Screenshots / render harness

`flutter_app/test/glass_render_test.dart` renders the bottom nav pill and the
message input bar on Chat Pro's canvas for every tier, in light/dark and
LTR/RTL, and writes to `/tmp/glass_shots`:

* `<case>.png` — the composed frame (the actual look),
* `<case>.ppm` + `<case>.json` — the same frame as raw RGB plus image
  diagnostics (`distinctColors` separates a real refraction frame from a flat
  one),
* `report.json` — per case: tier, whether the fragment program loaded, how many
  backdrop captures succeeded, and which render path was exercised
  (`refraction` vs `flat-material3`).

The `Liquid glass render harness` workflow runs it on Linux and uploads the
`liquid-glass-screenshots` artifact; the summary is also posted as check
notices.

**Important:** automated `flutter test` on a plain VM cannot execute fragment
programs, so the harness records `renderPath: flat-material3(no-shader-runtime)`
there. True refraction frames come from running the same harness on a device
(`flutter test -d <device> test/glass_render_test.dart`) or from the app build
itself — that is also the real-device check the Impeller caveat needs.

## Test bootstrap

`test/flutter_test_config.dart` disables `google_fonts` runtime fetching and
registers the bundled Inter faces (`assets/google_fonts/`, OFL-1.1) so no test
needs the network.

## Known limits (honest list)

1. **Impeller / `FlutterFragCoord`** — the shader was validated against Skia's
   convention (logical pixels). `glass_probe.frag` + `GlassCoordinateProbe`
   measure the convention on Android/iOS (where Impeller differs), classify it
   with a pure, unit-tested function and rescale; anything inconclusive — and
   the test VM, web and desktop — stays on logical pixels. **Still needs a
   real-device check on Android/iOS Impeller.**
2. **60 fps on mid-range hardware is not measured.** The tier ladder and the
   monitor are the safeguard, not a proven result. Measure with a release build
   on the target device.
3. **Backdrop resolution** — the backdrop is a `RepaintBoundary.toImage` at
   0.6x/0.35x, which stair-steps the *content* seen through the lens. Mitigated
   by a triangular 3-tap kernel (`uSmooth`, sized to one captured texel) plus a
   slight rim contrast, and by baking the static wallpaper layer sharper; a
   higher per-frame capture ratio would remove the rest but costs bandwidth.
4. **Text contrast** — the body tint is ~92% opaque and the rim band gets a
   contrast lift (`uEdgeContrast`) so labels sit on a nearly solid surface while
   the edge still refracts. Covered by token tests; still worth a manual
   contrast pass on device.
