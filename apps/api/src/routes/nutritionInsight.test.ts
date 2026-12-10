import { describe, expect, it, vi } from "vitest";
import { buildVoiceServer, INSIGHT_LOGGING_RESERVE } from "../aiServer";
import { UNKNOWN_NUTRIENTS, insightTotals, nutritionInsightOutputJSONSchema, validateNutritionInsight, type NutritionInsightRequest, type NutritionInsightResult } from "@macro/shared";

const env = { key: "", token: "test-token-long-enough-for-local-only", host: "127.0.0.1", port: 4001, model: "gpt-6-luna", transcriptionModel: "gpt-transcribe", effort: "xhigh" as const, production: false, clientHashes: {}, dailyLimit: 60, usageFile: undefined };
const headers = { authorization: `Bearer ${env.token}` };
const ramen = { mealTitle: "Lunch", name: "Instant ramen", portion: "1 pack", nutrition: { ...UNKNOWN_NUTRIENTS, calories: 380, proteinG: 8, fatG: 14, carbsG: 52, sodiumMg: 1700, fiberG: 2 } };
const apple = { mealTitle: "Snack", name: "Apple", portion: "1 medium", nutrition: { ...UNKNOWN_NUTRIENTS, calories: 95, proteinG: 0.5, fatG: 0.3, carbsG: 25, fiberG: 4.4 } };
const request = { requestID: "0b8f7c1e-6f0a-4b8a-9a43-0e0c3b4b0a11", date: "2026-12-10", inProgress: true,
  target: { calories: 3000, proteinG: 150, fatG: 83, carbsG: 413 }, foods: [ramen, apple] };

async function server(nutritionInsight = vi.fn(async (_input: NutritionInsightRequest): Promise<NutritionInsightResult> => ({ insight: "  \"The ramen alone used most of today's salt.\" ", tone: "watch" })), dailyLimit = env.dailyLimit) {
  return { nutritionInsight, app: await buildVoiceServer({ env: { ...env, dailyLimit }, ai: { interpret: vi.fn(), transcribe: async () => "", nutritionInsight } }) };
}

describe("nutrition insight", () => {
  it("returns one clean line and answers a retry from the cache", async () => {
    const { app, nutritionInsight } = await server();
    try {
      const response = await app.inject({ method: "POST", url: "/v1/nutrients/insight", headers, payload: request });
      expect(response.statusCode).toBe(200);
      expect(response.json()).toEqual({ insight: "The ramen alone used most of today's salt", tone: "watch" });
      await app.inject({ method: "POST", url: "/v1/nutrients/insight", headers, payload: request });
      expect(nutritionInsight).toHaveBeenCalledTimes(1);
    } finally { await app.close(); }
  });

  it("keeps the request strict and accepts a day with no target", async () => {
    const { app } = await server();
    try {
      const send = (payload: Record<string, unknown>) => app.inject({ method: "POST", url: "/v1/nutrients/insight", headers, payload });
      expect((await send({ ...request, requestID: "11111111-1111-4111-8111-111111111111", target: null })).statusCode).toBe(200);
      expect((await send({ ...request, requestID: "22222222-2222-4222-8222-222222222222", foods: [] })).statusCode).toBe(422);
      expect((await send({ ...request, requestID: "33333333-3333-4333-8333-333333333333", extra: true })).statusCode).toBe(422);
      expect((await send({ ...request, requestID: "44444444-4444-4444-8444-444444444444", date: "today" })).statusCode).toBe(422);
    } finally { await app.close(); }
  });

  it("leaves the last calls of the day for logging meals", async () => {
    const { app, nutritionInsight } = await server(undefined, INSIGHT_LOGGING_RESERVE + 1);
    try {
      const send = (id: string) => app.inject({ method: "POST", url: "/v1/nutrients/insight", headers, payload: { ...request, requestID: id } });
      expect((await send("11111111-1111-4111-8111-111111111111")).statusCode).toBe(200);
      const blocked = await send("22222222-2222-4222-8222-222222222222");
      expect(blocked.statusCode).toBe(429);
      expect(blocked.json().error).toBe("insight_daily_limit");
      expect(nutritionInsight).toHaveBeenCalledTimes(1);
    } finally { await app.close(); }
  });

  it("sums known nutrients for the model and leaves unknown ones null", () => {
    const totals = insightTotals(request);
    expect(totals.calories).toBe(475);
    expect(totals.fiberG).toBe(6.4);
    expect(totals.sodiumMg).toBe(1700);
    expect(totals.vitaminCMg).toBeNull();
  });

  it("rejects an empty line and caps a long one", () => {
    expect(() => validateNutritionInsight({ insight: " . ", tone: "good" })).toThrow();
    expect(validateNutritionInsight({ insight: "x".repeat(400), tone: "good" }).insight).toHaveLength(120);
    expect(nutritionInsightOutputJSONSchema.required).toEqual(["insight", "tone"]);
  });
});
