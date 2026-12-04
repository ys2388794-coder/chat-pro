# Liquid glass (package renderer)

The glass is drawn by [`liquid_glass_renderer`](https://pub.dev/packages/liquid_glass_renderer)
**1.0.0-dev.3** — the iOS 27 bevel-lens material, on Impeller + Flutter GPU. It
replaces the hand-rolled `FragmentProgram` from the earlier revisions of this
branch. There is no CPU backdrop capture and no custom `.frag` in the repo.

## Why dev.3 and not dev.2

| version | `environment.sdk` | resolves on CI (`channel: stable`) |
| --- | --- | --- |
| 1.0.0-dev.2 | `>=3.13.0 <3.14.0` | **no** — a current stable ships Dart 3.14+ |
| 1.0.0-dev.3 | `>=3.13.0 <4.0.0` | yes |

dev.3's changelog is explicit: *"restore the Dart SDK upper bound … cap at the
next major version"*. The dependency is pinned **exactly** (`1.0.0-dev.3`, no
caret) because 1.0.0-dev.0 rewrote the API with no deprecations.

## Where the glass is

Only the bottom chrome:

* `GlassNavPill` — floating bottom navigation, `LiquidRoundedSuperellipse(borderRadius: 28)`;
* `GlassInputBar` — message input + send button, same shape and radius;
* inside a chat, the send button.

Both sit in **one** `LiquidGlassLayer` (`GlassDockLayer`) and **one**
`LiquidGlassBlendGroup(blend: 8)`, so the whole dock costs a single backdrop
sample and the two shapes melt together when they come within 8 logical pixels.
In the tab shell the gap between bar and pill is 12 px at rest and animates to
2 px while the message field has focus — that is the merge.

Chat tiles, bubbles and modals stay flat Material 3.

## Material

* Settings: `LiquidGlassSettings.ios27Regular(brightness:)` — 20 pt bevel,
  60 pt displacement, `refractionFitsShape` on so the 64 pt pill's rim shrinks
  to fit and never samples past its centre line.
* Appearance: `LiquidGlassAppearance.ios27Regular(brightness:)` with the edge
  band at 12 % so the bevel still shows the backdrop.
* Body: the 92 % tint (`GlassTokens.light/dark.tint`) is painted inside the
  bevel by `PackageGlassSurface`, feathered with a small `ImageFilter.blur` so
  it does not end in a hard line against the bevel. That is the only blur in the
  design and it is not the mechanism.

## Fallback, and how you know it happened

Real glass needs **Impeller + Flutter GPU**. Both are switched on by
`flutter_app/tool/configure_android_release.py`, which the Android workflows run
after the platform project is generated:

* `AndroidManifest.xml` `<application>` meta-data:
  `EnableImpeller=true`, `EnableFlutterGPU=true`, `ImpellerBackend=vulkan`;
* `ios/Runner/Info.plist`: `FLTEnableFlutterGPU` = `true`.

They are configured by script because `flutter_app/android` and `flutter_app/ios`
are not in the repository — the workflows generate them.

`probeRealGlass()` runs in a post-frame callback right after the first frame and
sets `GlassController.realGlass`. When it is `false` the dock shows a visible
**“FakeGlass — no refraction”** chip (`GlassFallbackChip`): a device without
Flutter GPU is never a silent blur.

**Devices without Flutter GPU.** They still run. The package catches the failed
geometry-pipeline load and swaps the layer to `FakeGlass`; the chip appears; the
rest of the app is unaffected. Emulators usually have no usable Vulkan driver,
so this fallback is the expected result there, not a crash.

**Startup cannot hang.** `precacheRealGlass()` awaits `LiquidGlass.precache()`
before `runApp`, bounded by a timeout: on timeout or error the app starts anyway
and falls back. This is the guard against the reported emulator hang/abort path.

## Quality tiers

`GlassTier` no longer trades capture resolution (there is no capture):

| tier | behaviour |
| --- | --- |
| `full` | glass + blend group |
| `reduced` | glass, no blending/animated geometry |
| `staticTexture` | no backdrop sampling at all: opaque Material surface in the glass colours |

`GlassPerformanceMonitor` drops tiers on slow frames (45-frame window, 35 % slow
frames, 30-frame warm-up, 90-frame cooldown) and only ever drops. **60 fps on
mid-range hardware is still not measured**; the monitor plus the tier ladder is
the safeguard. “Reduce visual effects” switches everything to flat Material 3
via `ReduceEffectsTile`.

## Tests

`flutter test` runs on the Flutter test VM, which has neither Impeller nor
Flutter GPU, so the package paints FakeGlass there. The suite therefore checks
the integration, not the optics:

* `test/glass_surface_test.dart` — one layer per dock, blend group present, the
  focus gap animation, flat Material 3 with no `BackdropFilter` for
  “reduce effects”/solid tier/no-host, RTL mirroring, and the chip appearing
  only when the probe reports `false`;
* `test/glass_tier_test.dart` — tier ladder, monitor behaviour, the 92 % tint,
  the theme extensions, and the concentric corner-radius rule.

Real refraction has to be seen on a device (or an Apple/Android GPU host):
`flutter run --enable-flutter-gpu` with a physical phone that has a Vulkan
driver.
