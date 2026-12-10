# Macro

Macro is a native SwiftUI iPhone app for low-friction calorie and macro tracking. Meals, goals, profile settings, and drafts are stored locally with SwiftData.

The only backend is **Macro Voice API**, hosted at `https://macro-voice-api-production.up.railway.app`. It handles both steps of voice logging:

1. The iPhone uploads a recording to `POST /v1/audio/transcribe`. Railway calls OpenAI transcription and returns the transcript.
2. The iPhone displays the transcript in the meal composer. On Send prompt, it sends text and/or photos to `POST /v2/meals/interpret`. Railway calls OpenAI for a validated nutrition estimate or a batch of meal additions and edits. The existing per-meal correction and older builds still use v1.
3. The iPhone applies the result to its local diary.

Typed logging starts at step 2. The OpenAI key stays on Railway. A Mac server is not needed for the configured phone.

The green plus in the glass tab bar opens the meal composer without recording. It accepts up to ten photos from the system picker or camera, voice context appended to editable text, or either input alone. Blank submissions are blocked. See [photo and voice context](./docs/PHOTO_VOICE_CONTEXT.md) for limits and storage.

The Workout tab stores workouts by name, date, and duration on the device, separately from the nutrition diary. Workout entries do not affect nutrition totals and are not included in the nutrition diary export or reset.

Explicit references such as “the same garlic bread we logged last time” trigger a hidden lookup across the phone's local diary. Only matching food snapshots go to the API, which reuses their macros at the newly spoken quantity. Ordinary logs send no history. See [food history](./docs/FOOD_HISTORY.md).

The same composer can log new food and correct saved meals in one request. It asks for clarification before saving anything if an edit is unclear, and one Undo reverses the whole batch. See [compound meal edits](./docs/COMPOUND_MEAL_EDITS.md).

## Repository

- `apps/ios`: SwiftUI app, SwiftData persistence, Apple audio capture, native tests.
- `apps/api`: authenticated Voice API and its tests.
- `packages/shared`: voice request/response schema and validation.
- `deploy/voice`: Docker and Railway deployment configuration.
- `scripts`: local setup, Xcode project generation, packaging, credentials, and verification.
- `docs`: current product/design, implementation, and operating instructions.

The legacy Expo app, server-owned diary, database migrations, photo/barcode services, and old deployment files have been removed.

## Development

Use `master` as the starting point and pull request target for new work.
Railway builds and deploys the Voice API automatically from pushes to `master`. See [hosted API operations](./docs/SWIFT_HOSTED_API.md) for verification and rollback.

Use Node 22+ and Xcode with iOS 26+ support.

```sh
npm ci
npm run setup:ios
npm run ios
```

These commands run the local development variant. Put the server-side OpenAI key in ignored `apps/api/.env.voice`. For the hosted service, configure its HTTPS URL and a provisioned device credential in Profile > API connection. Credentials are stored in Keychain.

```sh
npm test
npm run typecheck
npm run test:voice-config
npm run test:ios-project
npm run package:voice
node scripts/test-voice-package.mjs
```

## Documentation

- [Product requirements](./PRD.md)
- [Build status and next work](./BUILD_PLAN.md)
- [Voice-first design brief](./docs/VOICE_FIRST_V1_BRIEF.md)
- [Figma redesign and rendered preview](./docs/design/FIGMA_REDESIGN.md)
- [Photo and voice context](./docs/PHOTO_VOICE_CONTEXT.md)
- [Swift implementation outline](./docs/SWIFT_IMPLEMENTATION_PLAN.md)
- [Local development](./docs/SWIFT_LOCAL_DEV.md)
- [Hosted API and deployment](./docs/SWIFT_HOSTED_API.md)
- [Verification evidence](./docs/SWIFT_VERIFICATION.md)

The hosted API currently serves provisioned devices. TestFlight, public accounts, cloud diary backup/sync, and user-facing import/restore are not implemented. A developer-only meal-history transfer is available in Debug builds; see the local development guide.
