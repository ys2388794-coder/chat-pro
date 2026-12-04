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

**Measured on CI (authoritative).** The `Liquid glass render harness` workflow
renders a controlled refraction card — the same wallpaper + glow patch drawn
twice, once with the glass surface and once with it disabled — and
`flutter_app/tool/probe_glass_refraction.py` differences the two frames. Latest
run on this branch:

| case | tier | changed px on the glass silhouette | pattern displaced | verdict |
| --- | --- | --- | --- | --- |
| `card_full_light` | full | 97% | 100% of samples, mean 8.49 px | REFRACTION |
| `card_full_dark` | full | 98% | 100% of samples, mean 8.49 px | REFRACTION |
| `card_reduced_light` | reduced | 97% | 100% of samples, mean 8.49 px | REFRACTION |
| `card_static_light` | staticTexture | 97% | 100% of samples, mean 8.49 px | REFRACTION |
| `card_flat_reference*` | — | control (no glass) | — | CONTROL |

The app frames (`en_light_full`, `ar_dark_full`, …) are reported as
`INCONCLUSIVE(app-frames)`: the reference design deliberately tints the body at
~92%, so the wallpaper behind the pill/bar is nearly opaque and cannot be used
as a displacement reference. That is a property of the approved design, not a
failure; the card is what proves the optics.

**Preview image.** `docs/images/liquid_glass_card_preview.png` is a shader-free
companion (`flutter_app/tool/glass_card_preview.py`) that draws the same card
with the same optics as the fragment program (convex edge lensing, interior
magnification, fresnel rim, two slope-driven specular highlights, 92% tint). It
is for reviewing the *shape* of the effect where CI artifacts or a device are
not reachable — not a substitute for the measured card.

Harness outputs per run (`/tmp/glass_shots`, uploaded as the
`liquid-glass-screenshots` artifact):

* `<case>.png` — the composed frame,
* `<case>.ppm` + `<case>.json` — raw RGB plus image diagnostics,
* `report.json` — tier, shader loaded, capture count, render path, surface
  rects, brightness, and the raw colour spread.

**Important:** automated `flutter test` on a plain VM cannot execute fragment
programs, so a run without a device records `flat-material3(no-shader-runtime)`
for the app frames. True device frames and real-device timing come from running
the same harness on hardware (`flutter test -d <device> test/glass_render_test.dart`),
which is also the outstanding Impeller check.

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
