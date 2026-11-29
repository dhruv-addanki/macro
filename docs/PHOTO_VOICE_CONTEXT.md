# Photo And Voice Meal Context

Implemented on `codex/photo-voice-context`, based on the separately preserved UI redesign commit `c48ba53` on `codex/figma-ui-redesign`. The feature PR targets that branch so it does not silently fold the earlier redesign into the photo-context diff. Neither branch is merged by this work.

## Preview

Actual iPhone 14 simulator render with synthetic label/text context:

<img src="./design/photo-voice-composer.png" width="320" alt="Macro meal composer with photo and editable context" />

## Composer

- Plus opens a draft without microphone activation. Add photos offers the native Photos picker and camera; Add voice context explicitly starts recording.
- The Photos picker uses selection-scoped access, not a request for the entire library. Camera permission is requested only when Take Photo is chosen. A denied permission offers Settings and library/text alternatives; an unavailable camera gives a usable error.
- Stopping, interruption, or the recorder's duration limit ends capture and transcribes into the same editable text. Existing text is preserved and additional voice segments append. No nutrition request or diary write occurs until Send prompt.
- Send prompt accepts photos, text/transcribed voice, or both. It is disabled with an input-required label when blank, and while recording, importing, transcribing, or awaiting transcription retry/discard. A failed recording is never silently ignored in favor of the other context.
- Photos have removable thumbnails. Keep draft and ordinary dismissal preserve input; Cancel discards the draft. Missing or unreadable photos fail before inference rather than falling back to text-only estimation.
- Existing target corrections, explicit food-history reuse, date handling, validation, and Undo remain in use. The model combines multiple views and labels without counting them as separate servings. Visual portions are estimates, not measured weights.

## Limits And Storage

Ten photos per draft is an app limit, not a claimed OpenAI maximum. ImageIO re-encodes selected/captured images as JPEG, applies orientation, omits source EXIF/GPS, and downsamples to a maximum 2048 px edge. Compression/downsampling steps enforce a 1 MB result per photo. Source files over 30 MB are rejected. Thumbnails are downsampled separately.

`MealPhotoStore` keeps a small ordered UUID manifest and protected JPEG files under `Application Support/MealPhotos/<draft UUID>`. Relative UUID-based file names survive app-container path changes. Existing SwiftData models and schema identifiers are unchanged. In-memory/custom-store tests use isolated directories, not the normal diary.

Photo files remain local for failed/unsent drafts. Completed/canceled submissions remove them; successful commits also clear cached request data so inline image bytes do not remain in completed submission records. Explicit diary clearing removes its context files. Diary export does not include photos or raw audio. No additional cloud storage or backup/sync is introduced.

## API

`POST /v1/audio/transcribe` is unchanged. The client now uses its result as editable context, without immediately invoking estimation.

`POST /v1/meals/interpret` adds optional `images`:

```json
{
  "text": "Two servings of the food in this label",
  "images": [
    { "mimeType": "image/jpeg", "base64": "<base64-encoded JPEG bytes>" }
  ]
}
```

The existing request IDs, selected/capture dates, timezone, correction target, and history fields are still required/validated as before. `text` may be empty only when at least one photo is supplied. Legacy requests may omit `images` entirely.

The route accepts at most ten JPEG/PNG image entries, validates format signatures/base64/byte limits, and accepts no remote URLs. Image payload allowance is approximately 13.5 MiB including base64 and a 128 KiB context budget; non-image context still has its own 128 KiB bound. Oversized photo collections are rejected before element traversal. Authentication occurs before body parsing, and existing rate/quota/concurrency controls remain. Image content/order participates in idempotency hashing and cached-request validation, including the resolved-history phase. Changed photos cannot reuse stale nutrition.

OpenAI receives native Responses `input_image` blocks with high detail, not base64 embedded into the text prompt. The remaining structured context is a separate text block. The configured model/reasoning, strict output schema, and `store: false` remain. Images and visible text are untrusted data. Photos are not written to the API filesystem or usage volume; provider processing policies still apply. See [OpenAI image inputs](https://developers.openai.com/api/docs/guides/images-vision).

## Rollout

No new production environment variables or API keys are required. The existing interpretation model must support image input. The current configured `gpt-6-luna`/`xhigh` passed the synthetic vision checks below.

1. Review/merge the preserved UI baseline and this feature, or explicitly retarget/rebase the stacked PR after the baseline reaches `master`.
2. Package, smoke-test, and explicitly deploy the photo-aware API using the existing hosted-API instructions. The hosted service is a curated local-source upload, not a GitHub autodeploy.
3. Only after that deployment succeeds, build/install the photo-aware app in place with the same bundle ID and signing team. Do not uninstall or clear the user's diary/Keychain. Old text-only clients remain compatible with the new server.
4. Check camera authorization/capture, real photo-library selection, voice transcription followed by explicit Send, and a combined estimate on an unlocked physical phone. Do not use a live Device Hub screen-control session while recording audio.

This implementation does not deploy Railway, merge the PR, or replace the installed phone app automatically.

## Verification

- API tests cover photo-only/mixed requests, empty/invalid/over-limit input, larger bodies, bounded non-image context, authentication, deduplication, and history resolution.
- SDK-boundary tests assert images are vision blocks only, label instructions are present, and structured output plus `store: false` remain.
- Native tests cover standalone/combined input, appending repeated transcription without logging, transcription retry/discard barriers, cancellation, missing photos, correction/Undo, cold draft recovery, cache invalidation, orientation, metadata stripping, limits, and file cleanup.
- Native UI tests use an isolated in-memory diary and synthetic photo fixtures. They cover empty composer, Photos/camera source choices, draft recovery, photo-only Send, removal with remaining text, keyboard submission, and large Dynamic Type, alongside existing manual/target/chart regressions.
- The opt-in live test uses only the committed synthetic nutrition-label fixture. Real `gpt-6-luna`/`xhigh` requests passed for photo-only one-serving input and combined two-serving input, with expected totals 157 and 314 kcal and matching macros. No personal photo/audio was uploaded.
- Camera capture and denied-permission behavior still require a physical-device check. The existing nonfatal SwiftUI keyboard frame warning remains; no warning-free claim is made.
- The unchanged dependency lockfile reports inherited audit findings (six production findings: four high and two low; fourteen including development dependencies). This feature adds no dependencies or dependency upgrades. Address those findings separately before wider distribution.

### Results: 2026-11-29

| Check | Result |
| --- | --- |
| API suite | 34 passed; 9 opt-in live tests skipped by default |
| Live synthetic vision checks | 2 passed: 157 kcal from the label alone, 314 kcal with two-serving text; matching macros |
| iPhone 14 simulator, 390 pt | 57 passed, 5 opt-in/device checks skipped, zero failures (`PhotoContextVerified.xcresult`) |
| iPhone 18 Pro simulator, final code | 58 passed, 5 opt-in/device checks skipped, zero failures; includes the final import-cancellation regression (`PhotoContextComplete.xcresult`) |
| Actual system Photos selection | Passed twice consecutively on iPhone 14, and again in the final iPhone 18 Pro suite |
| Stale-photo cache mutation check | Removing image comparison made its regression fail; the restored implementation passed |
| Typecheck / project generation / configuration | Passed; 33 project assertions and 5 configuration tests |
| Production API package and HTTP smoke test | Passed; no deployment performed |
| Physical-device SDK Release build | Passed unsigned; not installed on a phone |

The five skipped native checks require explicit live-service or physical-microphone opt-in. The 390 pt run preceded the final operation-bound import cleanup; the final iPhone 18 Pro run includes that change. Test counts above are logical tests; parameterized cases add three successful executions to each full native run. Screenshot evidence was inspected for empty, photo-only, combined, recording, and largest Dynamic Type layouts. Local `.xcresult` bundles are under ignored `.macro-data/`.

```sh
npm test
npm run typecheck
npm run test:ios-project
npm run test:voice-config
npm run package:voice
node scripts/test-voice-package.mjs

# Optional paid verification. Uses synthetic image data and the existing local key.
MACRO_TEST_LIVE_PHOTOS=1 npm test -w @macro/api -- --run src/modules/ai/photoContext.live.test.ts

# Seed an isolated simulator to enable actual system-picker selection coverage.
xcrun simctl addmedia <simulator-id> apps/api/src/modules/ai/fixtures/nutrition-label.jpg
```

Visual fixtures are gated by both `--uitesting` and `--composer-photos`; add `--composer-text` for combined context. They are DEBUG-only and do not seed or alter the ordinary diary. Local build/test results and screenshot artifacts live under ignored `.macro-data/PhotoContext*` paths.
