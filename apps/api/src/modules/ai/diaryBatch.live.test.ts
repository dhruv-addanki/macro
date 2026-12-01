import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import type { DiaryBatchRequest, DiaryBatchResult } from "@macro/shared";
import { buildVoiceServer } from "../../aiServer";
import { readVoiceEnv } from "../../lib/voiceEnv";

const lunch = { id: "b0525275-afb1-46a6-a6d7-ddabc491ac70", revision: 2, date: "2026-11-29", title: "Sandwich and soup", foods: [
  { name: "Sandwich", portion: "1 sandwich", calories: 400 }, { name: "Soup", portion: "1 bowl", calories: 175 }
] };
const pasta = { id: "d093afff-e267-42d0-ab1d-06bd01040176", revision: 3, date: "2026-11-23", title: "Pasta dinner", foods: [
  { name: "Pasta", portion: "1 serving", calories: 500 }
] };

async function withServer(text: string, check: (send: (input: DiaryBatchRequest) => Promise<DiaryBatchResult>, input: DiaryBatchRequest) => Promise<void>) {
  const env = { ...readVoiceEnv(), production: false, token: "synthetic-batch-verification-token", clientHashes: {}, dailyLimit: 5, usageFile: undefined };
  expect(Boolean(env.key), "Provide an OpenAI key via the existing local voice configuration").toBe(true);
  const app = await buildVoiceServer({ env });
  try {
    const send = async (payload: DiaryBatchRequest) => {
      const res = await app.inject({ method: "POST", url: "/v2/meals/interpret", headers: { authorization: `Bearer ${env.token}` }, payload });
      expect(res.statusCode, res.body).toBe(200);
      return res.json<DiaryBatchResult>();
    };
    await check(send, { requestID: randomUUID(), text, selectedDate: "2026-11-30", captureDate: "2026-11-30", capturedAt: "2026-11-30T19:00:00Z",
      timeZone: "America/New_York", target: null, recentLogs: [], previousQuestion: null,
      history: { phase: "initial", queries: [], matches: [] }, editContext: { phase: "initial", groups: [] } });
  } finally { await app.close(); }
}

describe.skipIf(process.env.MACRO_TEST_LIVE_BATCH !== "1")("live synthetic compound diary requests", () => {
  it("adds one meal and edits two prior meals in one plan", async () => {
    await withServer("Log one banana for today. Remove just the sandwich I logged at lunch yesterday; I didn't eat it. For the pasta I logged on November 23, change it to half the portion.", async (send, input) => {
      const lookup = await send(input);
      expect(lookup.action).toBe("lookup_history");
      expect(lookup.editQueries?.map((query) => query.date).sort()).toEqual([pasta.date, lunch.date]);
      const result = await send({ ...input, requestID: randomUUID(), editContext: { phase: "resolved", groups: lookup.editQueries!.map((query) => ({
        query, matches: [query.date === pasta.date ? pasta : lunch], truncated: false
      })) } });
      expect(result.action).toBe("batch");
      expect(result.logs).toHaveLength(1);
      expect(result.logs[0]?.foods.map((f) => f.name.toLowerCase())).toEqual([expect.stringContaining("banana")]);
      expect(result.edits).toHaveLength(2);
      expect(result.edits.find((edit) => edit.mealID === lunch.id)).toMatchObject({ revision: 2, deleteMeal: false, changes: [{ kind: "remove", index: 0 }] });
      expect(result.edits.find((edit) => edit.mealID === pasta.id)).toMatchObject({ revision: 3, deleteMeal: false, changes: [{ kind: "scale", index: 0, scale: 0.5 }] });
    });
  }, 180000);

  it("keeps past-tense new meals on the one-call path", async () => {
    await withServer("Yesterday I ate one banana.", async (send, input) => {
      const result = await send(input);
      expect(result.action).toBe("batch");
      expect(result.edits).toEqual([]);
      expect(result.logs.map((log) => log.date)).toEqual([lunch.date]);
    });
  }, 180000);

  it("does not invent an amount for a vague correction or save its accompanying addition", async () => {
    await withServer("Log a banana today. I ate a little less of the pasta I logged on November 23. Please lower the amount.", async (send, input) => {
      const lookup = await send(input);
      const result = lookup.action === "clarify" ? lookup : await send({ ...input, requestID: randomUUID(), editContext: { phase: "resolved", groups: lookup.editQueries!.map((query) => ({
        query, matches: [pasta], truncated: false
      })) } });
      expect(result.action).toBe("clarify");
      expect(result.logs).toEqual([]);
      expect(result.edits).toEqual([]);
      expect(result.question).toBeTruthy();
    });
  }, 180000);
});
