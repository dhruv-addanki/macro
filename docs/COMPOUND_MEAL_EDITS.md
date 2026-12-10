# Compound meal edits

Use the same meal composer for new food, edits to saved food, or both. For example: "Log a banana today, remove the fries from yesterday's lunch, and change yesterday's dinner rice to half the logged portion." Voice still transcribes into editable text, and optional photos go with that text when the user taps Send prompt.

1. The authenticated `POST /v2/meals/interpret` sends the prompt to OpenAI. Ordinary logs, including backdated ones, need one call and send no diary history.
2. When an edit needs a saved meal, the model requests a lookup. The iPhone searches its full local diary by date, meal title, and food or ingredient name. It sends compact snapshots for up to three matches per target and up to five targets, not entire meals' transcripts or the whole diary. Imported daily totals are excluded. Only explicitly requested "latest" matches are selected by recency.
3. The model returns new meals and exact food changes, or one follow-up question. An ambiguous or missing target, or an unclear portion, holds the whole submission. The original prompt and question stay in the draft so the user can add an answer by typing or voice.
4. The iPhone verifies target IDs, meal revisions, and original food indices before saving anything. The batch saves as one SwiftData transaction. One Undo restores all affected meals and removes the new ones. Repeated submissions of an already saved draft do not duplicate entries.

Item operations are remove, scale a portion, set one nutrient, replace, and append. Anything not targeted stays unchanged. Explicitly removing a whole meal or removing its last food removes the card. Explicit nutrition reuse is separate and never changes the source meal. Lookup matches local names and ingredients; it is not a semantic search, so a different name may need clarification. This does not change Workout data or require a new database or SwiftData migration.

## Rollout and tests

Deploy the updated Voice API before installing the updated iPhone client. The v1 endpoint and transcription remain compatible with older builds. The v2 API uses the same device authentication, quota, and server-side OpenAI configuration. It returns a proposal; only the phone writes to the diary.

Automated API and Swift tests cover lookup, validation, atomic saves, clarification, retries, and Undo. The simulator composer test exercises the same sheet with a deterministic response. Optional synthetic live model checks use the existing server key and never access a real diary:

```sh
MACRO_TEST_LIVE_BATCH=1 npm test -w @macro/api -- --run src/modules/ai/diaryBatch.live.test.ts
```

## Editing one logged food or meal

The pencil on a meal card, or on any food row inside an expanded card, opens the same voice/photo/text composer scoped to that item. The request goes to `POST /v1/meals/interpret` with the meal as `target` and, for a single food, `targetFoodIndex`. The model returns `update` with only the replacement food(s); the phone splices them into the original position and keeps every other food, the date, and earlier notes unchanged. One Undo restores the previous food. "Edit manually" on the card still opens the manual editor. Deploy the API before the iPhone build: older APIs reject the new `targetFoodIndex` field.
