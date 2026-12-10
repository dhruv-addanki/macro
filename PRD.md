# Macro Product Requirements

## Product

A simple native iPhone diary: describe what you ate with voice, text, and optional photos, receive a calorie and macro estimate, and see the result in the day's log. Typed descriptions and manual entry remain available. Workouts can be logged separately.

The current detailed design source is [VOICE_FIRST_V1_BRIEF.md](./docs/VOICE_FIRST_V1_BRIEF.md). This document replaces the requirements for the retired Expo app.

The current visual source is [Macro App Redesign in Figma](https://www.figma.com/design/VRHrnz4flwEISAvSVSnc1Q/Macro-App-Redesign?node-id=0-1). See [the redesign implementation](./docs/design/FIGMA_REDESIGN.md) for native rendering decisions and verification.

## Interface

Four tabs: Home, Progress, Workout, and Profile. A green Log meal action sits in the center of the Liquid Glass bar between Progress and Workout. It opens the meal composer from any tab, using the selected day on Home and today elsewhere. Use the Figma design's deep emerald background, off-white text, mint accents, Hanken Grotesk and JetBrains Mono, and compact date navigation. The page background is opaque.

Home shows a swipeable day, calorie goal progress, protein/fat/carbohydrate progress, and a vertical meal timeline. Collapsed cards show prominent calories, meal title, macros, and the running daily calorie count. Expanded cards show foods, portions, ingredients, assumptions, and edit/delete actions. A prominent add control opens a composer without starting the microphone. Add photos offers the system Photos picker and camera; Add voice context starts a recording. Stop transcribes into editable text without logging a meal. Send prompt submits the combined context.

Progress shows calorie and macro trends over time. Workout has a dumbbell icon and supports adding, editing, and deleting local workout entries with a name, date, and duration. Workouts do not affect calorie goals or nutrition totals. Profile holds lightweight goal inputs, editable goals, preferences, nutrition diary export, and API connection settings.

## Logging And Data

- Capture audio on the iPhone and send it over HTTPS to the Railway Voice API for OpenAI transcription.
- Send editable text and/or up to ten photos to the same service for a structured OpenAI nutrition estimate. Photo-only and voice/text-only submissions work; empty submissions are blocked.
- Re-encode photos on-device with orientation applied, metadata removed, a maximum 2048 px edge, and a 1 MB per-image limit. Keep recoverable photo drafts local and remove photo files and encoded request images after successful logging or cancellation.
- Validate dates, nutrition values, operation type, target IDs, and revisions before changing the local diary.
- From the same composer, add meals and correct individual foods across saved meals in one request. Commit all changes together with one Undo, or ask for clarification without changing the diary. See [compound meal edits](./docs/COMPOUND_MEAL_EDITS.md).
- Support multiple foods, draft recovery, manual edits, deletion, and per-meal corrections.
- Retain drafts on failure; never substitute fabricated results for an unavailable API.
- Keep meals, goals, profile, and recordings local. The server processes the required request context but has no cloud diary database.
- Keep OpenAI credentials on the server and device credentials in Keychain.
- Support offline diary reading, goals, charts, and manual entry; AI logging needs internet.

## Scope

The active implementation is SwiftUI/SwiftData plus Macro Voice API. The legacy Expo client, old API, and old PostgreSQL data are retired and are not import sources.

Out of scope: workout programming, exercise-calorie adjustments, barcode scanning, recipes/saved-meal management, social features, public signup, cloud sync, background recording, and TestFlight distribution. Photos are context for the existing meal composer, not a separate scan mode. AI nutrition and visually estimated portions remain editable estimates.

## Acceptance

A provisioned phone can record a meal, obtain transcription and nutrition through the hosted service with its Mac offline, save the result locally, correct it, and see consistent Home/Progress totals. Failed or duplicate requests must not silently lose drafts or duplicate meals.
