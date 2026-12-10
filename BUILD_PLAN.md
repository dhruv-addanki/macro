# Macro Build Status

## Active Architecture

- Native iOS 26+ SwiftUI app in `apps/ios`, with SwiftData, Swift Charts, Apple audio recording, and native Liquid Glass.
- Authenticated Fastify Voice API in `apps/api`, deployed on Railway from GitHub `master`.
- Shared structured request/result validation in `packages/shared`.
- OpenAI transcription and nutrition interpretation both run through the hosted Voice API.
- The iPhone owns the diary. Railway's `voice-usage` volume stores only the API operation counter.

See [the technical outline](./docs/SWIFT_IMPLEMENTATION_PLAN.md) and [hosted operations](./docs/SWIFT_HOSTED_API.md).

## Implemented

- Home, Progress, Workout, Profile, and a centered meal action in the Liquid Glass bar.
- Local workout history with name, date, and duration, separate from nutrition totals and storage.
- Day navigation, goals, and expandable meal cards.
- Voice, typed, and manual logging; corrections, clarification, Undo, and recoverable drafts.
- Photo context in the same composer: library/camera input, voice-to-editable-text, explicit Send, and protected recoverable photo drafts. See [feature and rollout](./docs/PHOTO_VOICE_CONTEXT.md).
- Local persistence, JSON export, and calorie/macro charts.
- Microphone capture validation and real physical-device recording checks.
- HTTPS hosting, server-side OpenAI key, per-device Keychain credentials, request limits, persistent daily quota, and bounded retries.
- Native tests, API tests, isolated deployment smoke checks, and live synthetic transcription/estimate verification.

## Cleanup

The old Expo app, legacy API routes, Prisma schema/migrations, Docker database setup, legacy local diary data, and obsolete deployment files have been removed. Current Swift and voice code stay in their existing paths. No old-data import is planned.

Railway retirement and its verification status are recorded in [SWIFT_VERIFICATION.md](./docs/SWIFT_VERIFICATION.md).

## Next Work

See the [Figma redesign implementation and verification record](./docs/design/FIGMA_REDESIGN.md).

1. Confirm the latest Railway deployment before updating the phone app, then verify real camera capture and combined voice/photo logging. Continue visual refinement and everyday physical-device testing.
2. Add diary import/restore before relying on JSON export as a complete backup workflow.
3. Set up durable app distribution/signing, such as TestFlight.
4. Before public signup, implement appropriate user access/provisioning and usage controls.
5. Add cloud diary sync only when requested.

Keep nutrition and workout logging lightweight and local. Do not reintroduce the retired database, Expo client, standalone photo/barcode services, or old API. Optional meal photos use the current Voice API.
