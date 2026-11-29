# Macro Figma Redesign Implementation Plan

Date: 2026-10-23
Status: Implemented on `codex/figma-ui-redesign`. The original outline below is retained as the planning record; see [implementation and verification](./design/FIGMA_REDESIGN.md) for the actual decisions and checks. Figma itself was not modified.

## Source Of Truth

[Macro App Redesign](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=0-1), inspected through Figma metadata, full design context, and rendered screenshots. The file currently has one page and four top-level frames:

| Screen | Figma node | Reference dimensions |
| --- | --- | --- |
| [Home - Daily Macro Log](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=2001-136) | `2001:136` | 390 x 1249.5 |
| [Log Meal - Voice & AI Capture](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=2001-2) | `2001:2` | 390 x 884 |
| [Progress - Macro Analytics](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=2001-365) | `2001:365` | 390 x 1206 |
| [Profile & Goal Settings](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=2001-607) | `2001:607` | 390 x 1040 |

These are scroll-content compositions, not four fixed-height iPhone viewports. Match the content at 390 pt width, then adapt to actual safe areas and screen sizes. The tab bar and Home add button remain anchored to the viewport, not the bottom of a 1249.5 pt canvas.

The redesign supersedes the old screenshot-based visual targets after approval. The existing PRD's logging and data rules continue to apply. Figma sample dates, nutrition, waveform amplitudes, and status labels are not production data or backend requirements.

## Implementation Boundary

Restyle the existing SwiftUI app in place. Do not start another app, introduce a WebView, translate the reference React literally, or replace SwiftData. Preserve the current bundle ID, signing, app icon, installed diary, imported history, goal history, API credentials, and deployment.

Keep `LocalStore`, `StoredModels`, `AIContracts`, `AIClient`, `LoggingController`, `AudioRecorder`, and the Railway Voice API behavior intact. Current code now includes history import and imported-food rendering; preserve those paths even where earlier documents predate them. No schema migration, cloud sync, backend redeployment, or new environment variables are required for this redesign.

The only new nonvisual behavior proposed below is presentation-level navigation: historical Progress windows, day-detail disclosure, and settings access. Each uses existing local data.

## Visual Specification

### Color And Material

| Role | Observed Figma values | Native treatment |
| --- | --- | --- |
| Home base | `#02120D` | Opaque full-screen brand background |
| Progress background | `#0A241B` -> `#041711` -> `#00110C` | Restrained dark tonal gradient |
| Profile background | `#0A241B` -> `#02120D` -> `#000C08` | Same family, darker lower edge |
| Primary text | `#D1E8DD` | Pale green/off-white, not pure white |
| Secondary / muted text | `#BBCABF` / `#86948A` | Named text roles, contrast checked in rendered glass |
| Main highlight | `#4EDEA3` | Ring, readings, selected details |
| Active tab | `#005236` fill, `#6FFBBE` foreground | Native tab styling where supported |
| Primary action | `#10B981` -> `#00BD85`; dark `#00422B` label | Mint/emerald filled action, not the old white glass-only button |
| Card reference | White 4% fill, white 12% border, restrained inner highlight | Genuine native Liquid Glass for meal cards; tune against actual rendering |

Remove the old curved-line background texture: it is absent from these new screens. Preserve a subtle broad light-to-dark field, not visible decorative blobs. The page remains opaque. Use one material treatment per surface rather than layering several glass effects. Charts and grouped settings can use a subdued tinted surface to match the reference without making every sub-row glass.

Native materials will not reproduce CSS blur/shadow stacks numerically. Match perceived darkness, edge contrast, and translucency on the actual device; document remaining differences instead of claiming pixel identity.

### Typography And Assets

User confirmed: **bundle the Figma fonts**, rather than replace them with Apple's system font.

- Hanken Grotesk Regular / Medium / Semibold: labels, headings, meal titles, large calorie totals.
- JetBrains Mono Regular / Medium / Bold: percentages, macro values, dates/ranges where shown, and chart values.
- Baseline sizes: 30 pt page titles; 34 pt Home total; 30 pt meal calories; 22 pt chart titles/ring percentage; 18 pt meal titles and Profile values; 16 pt ordinary rows/actions; 11-12 pt metadata.
- Use `.custom(..., relativeTo:)` for Dynamic Type, and verify registered PostScript names and actual rendered weights. Keep custom tracking at zero; treat line wrapping as adaptive rather than reproducing negative tracking from the export.
- The file also reports Liberation Mono on meal `kcal` captions and Nimbus Sans on the Profile wordmark. Inventory those exact styles before asset integration; do not silently substitute them or assume they are intentional import fallbacks. Preserve them if intended and redistributable; otherwise document the proposed normalization to the two approved primary families.
- Obtain redistributable font files with license notices. Register files in `Config/Info.plist` and both Xcode resource configuration and the project generator.
- Figma returns vector assets for icons, not mapped SF Symbol names. Download the actual static app icon assets into the asset catalog during implementation; use existing assets only for verified exact matches. Do not redraw or silently swap their silhouettes. Exclude mock device status-bar graphics.
- Ring, progress bars, charts, and waveform are live data visualizations, not static exported artwork. Implement their measured geometry natively.

### Geometry

| Element | Reference |
| --- | --- |
| Page insets | 20 pt; content width 350 at a 390 pt canvas |
| Home summary `2001:168` | 350 x 279; radius 28; approximately 20 pt inner padding |
| Home ring `2001:176` | 112 x 112 container; inset ring track and rounded stroke ends |
| Macro tracks | 4 pt tall, three equal columns, 12 pt column gap |
| Meal cards `2001:231`, `2001:285` | Radius 24; approximately 20 pt padding; 14 pt vertical gap |
| Example expanded/collapsed meals | 340.5 / 144 pt tall; content-driven, never fixed heights |
| Add button | 56 x 56; 24 pt right inset; sits above navigation |
| Navigation `2001:348` | 280 x 66 at 390 pt width; pill silhouette; 24 pt bottom offset in mock |
| Chart panels | Radius 16; approximately 16 pt padding; 14 pt gaps |
| Chart plots | Calories 144 pt tall; protein/fat 112 pt; full carbs plot follows the same pattern |
| Profile grouped panels | Radius 16; 20 pt horizontal row insets; 14 pt vertical row padding |
| Voice sheet `2001:69` | 542 pt mock height; radius 36; approximately 24 pt side insets |
| Voice waveform / actions | 96 pt waveform well; 56 pt controls; 16 pt control gap |

Use SwiftUI layout and measured content, not absolute Figma coordinates. Small glyphs can retain their visual size while receiving at least 44 pt hit regions. Larger text sizes reflow rather than shrink until unreadable.

## Screen Mapping

### Home

Modify `Features/Home/HomeView.swift` and `Features/Home/MealLogCard.swift`.

1. Rebuild the compact masthead/date area with the new typography and muted chevrons. Retain selected-date binding, horizontal day swipe, and Today return behavior.
2. Extract the current private `DailySummary` into `Features/Home/DailySummaryView.swift`. Build the new rounded summary with a day badge, 112 pt mint ring, large total, goal subtitle, remaining/over pill, separator, and three macro tracks.
3. Make the badge date-aware: Today only for today. Ring fill caps at 100%, but actual intake and over-goal values remain visible. No-goal state keeps Set goal and does not block logging.
4. Add the Logged meals section header. Proposed Detailed breakdown behavior: expand/collapse the day's meal cards in place. Move expansion state to a set of meal IDs owned by Home so bulk expansion and individual toggles stay consistent; it is UI state, not persisted diary state.
5. Match the calorie-left/title-right card hierarchy, mint macro numbers, compact monospaced running total, thin separators, and item/portion/calorie rows. Expanded reference uses stacked macro labels; collapsed reference uses inline values. Both adapt to long titles.
6. Do not copy the sample's truncated contents: the visible 45 + 300 + 150 kcal rows do not sum to its 855 kcal title, and its displayed meal samples do not explain the 2,684 daily total. Real cards show all stored food rows and always derive totals from `Nutrition`.
7. Preserve Edit, Correct, Delete, nutrition provenance, assumptions, transcript, unknown extra nutrients, and running total. Keep secondary operations in a compact expanded footer/disclosure below the reference rows, not removed just because the mock omits them.
8. Preserve imported daily-estimate rows and their explicit aggregate-only nutrition semantics. Never infer missing per-food calories from the visual mock.
9. Restyle the add button with the mint treatment. Keep typed and manual entry discoverable; their controls may sit below the meal list using the same quieter styling. Keep unfinished drafts and pending/error states.

### Voice Capture

Modify `Features/Logging/VoiceLogSheet.swift` and its presentation in `App/AppRootView.swift`.

- Keep a native `.sheet` and the existing recording controller. Use the 542 pt composition as a normal-size detent target, with a large/scrollable layout for keyboard and accessibility sizes.
- Match close control, centered title, header separator, date, recording-status pill, actual input-device label, waveform well, keyboard control, prominent Stop and send, and Keep draft.
- Render the existing measured `audio.levels`, `duration`, and `inputName`. Never animate fake speech detection or hard-code iPhone Microphone.
- Present over the actual selected Home and use native modal dimming. The mock's background dashboard differs from the new Home summary; do not build a second fake dashboard just for the sheet.
- Preserve transitions for permission denial, interruption, recording ready, typing, transcribing, interpreting, clarification, failure/retry, correction conflict, saving, cancellation, and draft recovery. Only the recording state is specified visually by Figma; the other states inherit this design language.
- Keep native dismissal restrictions while recording/busy, and existing close-versus-Keep draft semantics. No changes to audio routing, thresholds, upload format, request IDs, or the two-stage OpenAI flow.

### Progress

Modify `Features/Progress/ProgressView.swift`.

- Retain Swift Charts and the 7/30-day selector. Match the combined range control, date label, logged-days line, four tinted metric panels, inline averages, target labels, mint gradient bars, sparse grid, and dashed goal references.
- Use shared panel rendering for Calories, Protein, Fat, and Carbs. The mock's Carbs frame is only a header preview; render its complete chart when scrolled, not a permanently missing chart.
- Add an in-memory range-end date for the header's Previous/Next period actions: shift by the selected 7 or 30 days, stop forward navigation at today, and expose a return-to-current-period action when historical.
- Derive labels, averages, and counts from the selected range. Keep gaps for unlogged dates, exclude them from averages, and use each day's historical effective goal. Do not freeze chart scales to the sample's 4,000/400/200 values.
- Retain tap-to-select and open that day's Home diary. Handle empty ranges, all-zero logged days, missing goals, changed goals, and selected dates outside a newly chosen range.
- If a range spans goal changes, label the headline target clearly as the end-of-range goal or Goals vary; never imply the entire range had one constant goal.

### Profile

Modify `Features/Profile/ProfileView.swift`; style existing editors in `GoalSetupView.swift`, `ConnectionSettingsView.swift`, and the existing `GoalEditor`/`PrivacyView` definitions.

- Match the centered title, Daily targets heading, grouped calorie/protein/fat/carbs rows with icons and pencil affordances, mint Calculate my goal action, grouped Preferences, segmented units, and secondary settings group.
- Derive macro percentages from stored targets: protein/carbs grams x 4 and fat grams x 9 divided by calorie goal. Do not hard-code 25/30/45 after custom edits; omit percentage when no valid calorie target exists.
- Target rows open the existing goal editor, ideally focusing the tapped field. Preserve effective-from date, custom targets, balanced-split option, validation, and explicit save.
- Preferences continue to use stored profile values and existing calculator form; changing units must not recalculate or rewrite historical goals. No new weight-tracking feature.
- Keep API connection available in the secondary settings group, even though Figma omits it. Privacy & data continues to expose on-device storage, export, and explicitly confirmed deletion.
- Language & region is a new affordance with no provided destination. Proposed minimal destination: read-only current device language/region plus a legitimate app-settings link where supported. This does not add translations or change the diary's date/timezone rules.
- Do not include explanatory placeholder text or inactive settings rows merely to mimic the screenshot.

## Decisions And Known Fidelity Exceptions

| Figma detail | Proposed implementation decision |
| --- | --- |
| Live Sync / IN SYNC / Synchronized | Use On this iPhone or omit the status. Cloud sync does not exist; do not add or imply it as part of a redesign. |
| Three-tab pill | Keep genuine native `TabView`, existing tab state, and Liquid Glass. Tune supported tint/material options and compare early. Exact 280 x 66 dimensions and the selected green pill may differ by iOS version. A custom tab bar requires an explicit follow-up decision if exact geometry takes priority over native chrome. |
| Home has chevrons in both masthead and date row | Both pairs change the selected day if retained for exact composition; enlarge invisible hit areas. No separate invented date mode. |
| Profile masthead previous/next section | No destination frames are provided. Proposed mapping is adjacent tabs, wrapping Home/Progress/Profile, with explicit accessibility labels; confirm before implementing this new navigation. |
| Detailed breakdown link | Proposed expand-all/collapse-all for existing cards, not an invented analytics screen. |
| Profile Language & region | Proposed limited device-settings destination above; full localization is out of scope. |
| Progress fake status bar | Discard; iOS owns time, connection, battery, safe areas, and home indicator. |
| Tiny/low-contrast annotations | Match at baseline where readable; accessibility and legibility take priority over clipping or invisible text. |
| Typography export inconsistencies | Main two families are approved. Audit Liberation Mono/Nimbus Sans exceptions before normalizing. No negative tracking. |

These decisions make the plan executable without pretending the mocks specify every interaction. They are proposed defaults, not changes already made or approved beyond the user's font choice.

## File-Level Work Packages

All paths below are relative to the repository root.

| Work package | Files |
| --- | --- |
| Shared palette, type, backgrounds, glass roles | `apps/ios/Macro/Design/MacroTheme.swift`; add `MacroTypography.swift` only to keep font registration/styles separate |
| Colors, exact icons, licensed fonts | `apps/ios/Macro/Assets.xcassets`; new `apps/ios/Macro/Resources/Fonts`; `apps/ios/Config/Info.plist` |
| Reproducible resource wiring | `apps/ios/Macro.xcodeproj/project.pbxproj`; `scripts/generate-ios-project.rb` (preserve existing signing/configuration) |
| Root tint, native tab styling, sheet presentation | `apps/ios/Macro/App/AppRootView.swift`; scoped tint change in `MacroApp.swift` only |
| Home summary/list/drafts/FAB | `apps/ios/Macro/Features/Home/HomeView.swift`; new `DailySummaryView.swift` |
| Meal states/expansion/details | `apps/ios/Macro/Features/Home/MealLogCard.swift` |
| Recorder and nonrecording presentation states | `apps/ios/Macro/Features/Logging/VoiceLogSheet.swift` |
| Charts, range navigation, selected-day display | `apps/ios/Macro/Features/Progress/ProgressView.swift`; extract a pure range helper only if needed for focused tests |
| Profile and supporting forms | `apps/ios/Macro/Features/Profile/ProfileView.swift`, `GoalSetupView.swift`, `ConnectionSettingsView.swift`; `Features/Logging/ManualMealEditor.swift` for consistent secondary styling |
| Isolated fixtures and regression tests | `apps/ios/MacroTests/DiaryTests.swift`; `apps/ios/MacroUITests/MacroUITests.swift`; a DEBUG-only fixture helper if necessary |
| Visual references and verification record | `docs/design/` and a new redesign verification note; update PRD/brief visual-source links once implementation is approved |

Avoid a general-purpose component framework. Extract only repeated real components: typography, glass surface roles, summary, and chart panel. No server files or stored model schema changes are planned.

## Execution Order And Acceptance Gates

1. **Reference and assets:** resolve the small behavior/fidelity decisions, retrieve exact font/icon assets and licenses, establish named palette/type tokens. Verify all bundled fonts resolve correctly, and assets have nonempty content and correct bounds.
2. **Shared shell + Home:** validate native tab-bar appearance first, then implement summary, card states, date navigation, FAB, and preserved secondary controls. Review against the Home frame before propagating styling across the app.
3. **Capture:** implement the recording sheet visual treatment, then every existing nonrecording/error state. Validate keyboard, safe area, cancellation, and draft preservation without live API calls.
4. **Progress + Profile:** render data-driven panels, historical range navigation, grouped settings and restyled existing forms. Ensure all visible actions have real destinations.
5. **Regression and visual QA:** run native unit/UI tests, capture deterministic reference states, compare renders, fix in-scope visual differences, and perform physical-device verification. Only then update the installed build in place.

### Verification Matrix

- Use synthetic fixtures in the existing `--uitesting` in-memory store. Do not seed, clear, import into, or rewrite the real diary for screenshot matching. Never enable developer history-refresh launch flags during visual testing.
- Capture Home with collapsed and expanded meals, empty/no-goal/over-goal states, drafts, long meal names, and imported daily estimates.
- Capture recording with deterministic test metering, typing with keyboard, processing, failed/retry, clarification, and correction. Test actual audio separately; a visual waveform fixture is not evidence the microphone works.
- Capture 7-day/30-day Progress with gaps, historical ranges, changed goals, no entries, and day selection. Verify totals/averages against local data.
- Capture Profile, targets editor, calculator, privacy, connection, and manual entry. Validate unit switching and effective-dated goal saves.
- Compare at the 390 pt reference width and compact/large supported iPhone sizes, plus accessibility Dynamic Type, Reduce Motion, and Reduce Transparency. Check scroll reachability, no clipped text, and no tab/FAB overlap.
- Run existing tests for create/correct/Undo/delete/backdate, persistence/reopen, import replay, atomic validation, cancellation, silence rejection, and credential scoping. Add focused tests for period navigation and expand-all behavior.
- Compare Figma and simulator screenshots region-by-region for layout, typography, color, material, icons, and control bounds. Exclude system chrome from pixel comparisons; native glass and font rasterization need visual review, not an invented exact-diff guarantee.
- Perform an in-place device install only during implementation, with diary and Keychain intact. Verify genuine glass and one explicit recording/logging smoke test; do not upload personal audio merely to validate visuals.

Completion means all four redesign screens are rendered and interactive, existing flows remain available, real data remains intact, and any deliberate native-platform differences are documented. This planning pass did not run builds/tests or make paid OpenAI requests.
