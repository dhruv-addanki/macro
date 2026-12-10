# Macro Figma Redesign

The redesign was implemented in commit `c48ba53`, based on `master` commit `23a04a0`. See [PR #2](https://github.com/dhruv-addanki/macro/pull/2) for integration with the photo and voice composer.

The preview below records the original redesign. The current bar keeps `TabView` for navigation state and uses a custom SwiftUI Liquid Glass capsule for Home, Progress, the centered meal action, Workout, and Profile. The meal action is not a tab. Workout history uses a separate local SwiftData store.

## Reference And Scope

Source: [Macro App Redesign](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=0-1).
The implementation uses the Home (`2001:136`), Progress (`2001:365`), Profile (`2001:607`), and recording (`2001:2`) frame contexts and screenshots. Figma content was read, not edited.

Home, the recording/typing flow, charts, Profile, manual entry, target editing, calculator, connection settings, privacy, startup/errors, and Undo share the new dark emerald palette. The page is opaque; meal cards use native SwiftUI Liquid Glass. Charts and settings use quieter tinted surfaces. Colors live in the asset catalog and text styles in `MacroTypography.swift`.

Existing SwiftData models, history imports, food-history lookup, request caching, credentials, audio capture, and the hosted Voice API retain their behavior. No schema migration or server deployment is part of the redesign. UI fixtures require both `--uitesting` and `--redesign-fixtures` in a DEBUG build and only populate the in-memory test store.

## Assets

- Hanken Grotesk Regular, Medium, SemiBold: [upstream font files](https://github.com/marcologous/hanken-grotesk/tree/master/fonts/ttf).
- JetBrains Mono Regular, Medium, Bold: [upstream font files](https://github.com/JetBrains/JetBrainsMono/tree/master/fonts/ttf).
- Both font license notices are included alongside the fonts in `Macro/Resources/Fonts` and copied into the app bundle. Bundled font names are checked by a native test.
- Figma's isolated Nimbus Sans wordmark and Liberation Mono unit-caption styles were normalized to the approved Hanken Grotesk and JetBrains Mono families. This avoids introducing two additional families for incidental labels.
- The 27 app icon assets (arrows, target symbols, navigation, recorder, and settings glyphs) are the original Figma SVG exports, with their original root dimensions preserved. Asset-catalog template rendering supplies the screen's tint. Device status-bar art is intentionally excluded; live gauges/charts/waveforms are native data views.
- The existing apple app icon is unchanged. No temporary Figma URLs are used at runtime.

## Behavior And Native Differences

- Native `TabView` provides Home / Progress / Profile and the floating glass tab bar. Its OS-controlled silhouette, selected treatment, and typography vary slightly from the reference's 280 x 66 custom pill. Native inset-grouped Profile lists also retain the system's section corner geometry rather than drawing a second custom list shell.
- Native sheets provide modal dimming, dismissal, keyboard avoidance, and system grab handles. The recording sheet uses a 542 pt detent with a large alternative and large-only presentation at accessibility sizes. Focusing the text editor selects the large detent; the editor has a stable 160 pt scrollable viewport.
- Home's add control sits in a reserved safe-area lane above the tab bar. Expanded actions and the last meal can scroll fully clear of it.
- The masthead and date chevrons both move by day. Profile masthead arrows switch to adjacent tabs. Progress arrows page by the selected 7/30-day window and stop at today.
- Detailed breakdown expands/collapses existing cards. Expanded cards retain all foods, running totals, Edit/Correct/Delete, transcript, assumptions, and nutrition provenance. The Figma sample's partial food list is not used as real nutrition data.
- The original Live Sync/Synchronized labels are replaced by On this iPhone. There is no implied cloud synchronization.
- Goal percentages and all sample-like nutrition values come from stored data. Chart gaps, logged-day averages, historical goals, and changed-goal labels remain accurate.
- Carbs is a full chart when scrolled, even though its reference frame contains only a header preview.
- API connection remains in Profile. Language & region shows the current device settings and offers the system settings link; it does not add translations.
- Text reflows for large sizes; custom tracking is zero. System chrome and optical font/material rendering are excluded from pixel-identity claims.

## Verification

The implementation was compared region-by-region with fresh renders of all four Figma frames at a 390 pt iPhone width and on a larger iPhone simulator. Checks covered typography, glyph geometry, ring and macro layout, card expansion, chart surfaces, Profile grouping, the recording sheet, and large accessibility text. The source's long canvases scroll within real device safe areas; they are not scaled down to fit the viewport.

![Native Home, Progress, Profile, and voice screens](./redesign-preview.png)

This preview contains synthetic nutrition data from the isolated in-memory UI test store. It is not a screenshot of the user's diary or proof of a live microphone/API test.

### Checks

| Check | Result |
| --- | --- |
| Full native simulator suite, 390 pt iPhone 14 | 38 passed, 5 opt-in tests skipped, no failures; final run `.macro-data/RedesignComplete.xcresult` |
| Final keyboard, typed logging, correction, Undo, and navigation regression | Passed after the sheet/editor presentation changes |
| Manual add/edit/delete, Undo, and effective-dated goal save | Passed on the 390 pt layout |
| New historical-period boundary tests | Passed, including forward clamping, DST-week days, and leap-day coverage |
| Mutation check | Temporarily reversing the forward clamp failed the new period test as expected; original condition restored before the passing suite |
| Font integration | All six native font names resolve without fallback |
| Static Figma assets | All 27 SVGs are nonempty, retain positive original root dimensions, and have matching app callsites |
| Project generator tests | 3 tests, 33 assertions, no failures |
| Larger iPhone and accessibility text | Screenshots inspected; large text reflows, fixed ring/badge content remains legible, and expanded actions scroll clear of the add control |
| Signed iOS device build | Passed using the current provisioning profile |
| Whitespace/diff validation | `git diff --check` passed |

The iOS 27 simulator records a nonfatal SwiftUI `Invalid frame dimension (negative or non-finite)` warning when the text editor gains/loses focus. The captured stack is inside SwiftUI; the warning persists with both fixed and flexible editor sizing. Typed submission, correction, and Undo all pass, but the warning is not claimed resolved.

No live OpenAI request, personal recording upload, backend deployment, schema migration, or production diary rewrite was performed for visual verification.

### Device Handoff

The final signed build is at `.macro-data/RedesignDevice/Build/Products/Debug-iphoneos/Macro.app`. An in-place install was attempted on the paired iPhone, without uninstalling or clearing the app. CoreDevice could not establish trusted wireless connectivity, so installation and a physical-device recording smoke test are not confirmed. The app can be installed by connecting/unlocking the phone and running the Macro scheme in Xcode. Existing diary and Keychain data must remain intact; no reset is needed.

Xcode was opened to `apps/ios/Macro.xcodeproj`. The app was installed and launched on the 390 pt simulator with isolated visual fixtures. The Simulator GUI application was unavailable in the selected Xcode installation, so the rendered preview above is the immediate visual handoff. The pre-branch workspace backup stash is preserved.

Reproducible visual launch flags:

```text
--uitesting --redesign-fixtures
--uitesting --redesign-fixtures --redesign-expand
--uitesting --redesign-fixtures --redesign-progress
--uitesting --redesign-fixtures --redesign-profile
--uitesting --redesign-fixtures --redesign-voice
```

The voice-reference flag displays deterministic test metering without recording audio. It is a screenshot fixture, not a microphone check. Normal recording uses only actual metering and the actual audio route.
