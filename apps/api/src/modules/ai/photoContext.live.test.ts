import { readFileSync } from "node:fs";
import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { buildVoiceServer } from "../../aiServer";
import { readVoiceEnv } from "../../lib/voiceEnv";

describe.skipIf(process.env.MACRO_TEST_LIVE_PHOTOS !== "1")("live synthetic photo context", () => {
  it.each([
    { text: "", servings: 1 },
    { text: "I ate exactly two servings of the product in this nutrition label.", servings: 2 }
  ])("reads the label with $servings serving(s) and optional text", async ({ text, servings }) => {
    const env = { ...readVoiceEnv(), production: false, token: "synthetic-photo-verification-token", clientHashes: {}, dailyLimit: 4, usageFile: undefined };
    expect(Boolean(env.key), "Provide OPENAI_API_KEY via the existing local voice configuration").toBe(true);
    const app = await buildVoiceServer({ env });
    try {
      const base64 = readFileSync(new URL("./fixtures/nutrition-label.jpg", import.meta.url)).toString("base64");
      const result = await app.inject({ method: "POST", url: "/v1/meals/interpret",
        headers: { authorization: `Bearer ${env.token}` }, payload: {
          requestID: randomUUID(), text, images: [{ mimeType: "image/jpeg", base64 }],
          selectedDate: "2026-11-29", captureDate: "2026-11-29", capturedAt: "2026-11-29T19:00:00Z",
          timeZone: "America/New_York", target: null, recentLogs: [], previousQuestion: null,
          history: { phase: "initial", queries: [], matches: [] }
        } });
      expect(result.statusCode, result.body).toBe(200);
      const proposal = result.json();
      expect(proposal.action).toBe("create");
      const foods = proposal.logs.flatMap((log: { foods: Array<{ nutrition: Record<string, number> }> }) => log.foods);
      for (const [key, amount] of Object.entries({ calories: 157, proteinG: 5, fatG: 7, carbsG: 19 })) {
        const actual = foods.reduce((total: number, food: { nutrition: Record<string, number> }) => total + food.nutrition[key]!, 0);
        expect(actual, key).toBeCloseTo(amount * servings, 1);
      }
    } finally { await app.close(); }
  }, 180000);
});
