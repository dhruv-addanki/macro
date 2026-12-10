import { describe, expect, it, vi } from "vitest";
import { buildVoiceServer, BACKFILL_LOGGING_RESERVE } from "../aiServer";
import { OPTIONAL_NUTRIENTS, UNKNOWN_NUTRIENTS, nutrientBackfillOutputJSONSchema, type BackfillNutrients, type NutrientBackfillRequest, type NutrientBackfillResult } from "@macro/shared";

const env = { key: "", token: "test-token-long-enough-for-local-only", host: "127.0.0.1", port: 4001, model: "gpt-6-luna", transcriptionModel: "gpt-transcribe", effort: "xhigh" as const, production: false, clientHashes: {}, dailyLimit: 60, usageFile: undefined };
const headers = { authorization: `Bearer ${env.token}` };
const oldFood = { mealTitle: "Breakfast", name: "Oatmeal", portion: "1 cup cooked", ingredients: ["oats", "water"],
  nutrition: { ...UNKNOWN_NUTRIENTS, calories: 166, proteinG: 6, fatG: 3.6, carbsG: 28, sodiumMg: 9 } };
const request = { requestID: "0b8f7c1e-6f0a-4b8a-9a43-0e0c3b4b0a11", foods: [oldFood] };
const estimate = { ...Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, 1])), sodiumMg: 500, caffeineMg: 0, alcoholG: null } as BackfillNutrients;

async function server(fillNutrients = vi.fn(async (_input: NutrientBackfillRequest): Promise<NutrientBackfillResult> => ({ foods: [estimate] })), dailyLimit = env.dailyLimit) {
  return { fillNutrients, app: await buildVoiceServer({ env: { ...env, dailyLimit }, ai: { interpret: vi.fn(), transcribe: async () => "", fillNutrients } }) };
}

describe("past food nutrient backfill", () => {
  it("fills missing nutrients without touching macros or values the food already had", async () => {
    const { app, fillNutrients } = await server();
    try {
      const response = await app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: request });
      expect(response.statusCode).toBe(200);
      const [food] = response.json().foods;
      expect(Object.keys(food).sort()).toEqual([...OPTIONAL_NUTRIENTS].sort());
      expect(food).not.toHaveProperty("calories");
      expect(food.sodiumMg).toBe(9);
      expect(food.fiberG).toBe(1);
      expect(food.caffeineMg).toBe(0);
      expect(food.alcoholG).toBeNull();
      // A retried batch is answered from the cache, not billed again.
      await app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: request });
      expect(fillNutrients).toHaveBeenCalledTimes(1);
    } finally { await app.close(); }
  });

  it("rejects an answer that does not cover every food", async () => {
    const { app } = await server(vi.fn(async (_input: NutrientBackfillRequest): Promise<NutrientBackfillResult> => ({ foods: [estimate, estimate] })));
    try {
      expect((await app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: request })).statusCode).toBe(502);
    } finally { await app.close(); }
  });

  it("clips long stored text but keeps the request strict", async () => {
    const { app, fillNutrients } = await server();
    try {
      const long = { ...oldFood, name: "n".repeat(300), ingredients: Array.from({ length: 40 }, () => "i".repeat(300)) };
      expect((await app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: { ...request, foods: [long] } })).statusCode).toBe(200);
      const received = fillNutrients.mock.calls[0]![0].foods[0]!;
      expect(received.name).toHaveLength(200);
      expect(received.ingredients).toEqual(Array(30).fill("i".repeat(200)));
      const bad = [{ ...oldFood, extra: true }, { ...oldFood, nutrition: { ...oldFood.nutrition, ironMg: -1 } }];
      for (const food of bad) {
        expect((await app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: { ...request, requestID: "5a3c2f9e-1d2b-4c6a-8e7f-9a0b1c2d3e4f", foods: [food] } })).statusCode).toBe(422);
      }
      expect((await app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: { ...request, foods: Array(11).fill(oldFood) } })).statusCode).toBe(422);
    } finally { await app.close(); }
  });

  it("leaves the last calls of the day for logging meals", async () => {
    const { app, fillNutrients } = await server(undefined, BACKFILL_LOGGING_RESERVE + 1);
    try {
      const send = (id: string) => app.inject({ method: "POST", url: "/v1/foods/nutrients", headers, payload: { ...request, requestID: id } });
      expect((await send("11111111-1111-4111-8111-111111111111")).statusCode).toBe(200);
      const blocked = await send("22222222-2222-4222-8222-222222222222");
      expect(blocked.statusCode).toBe(429);
      expect(blocked.json().error).toBe("backfill_daily_limit");
      expect(fillNutrients).toHaveBeenCalledTimes(1);
    } finally { await app.close(); }
  });

  it("asks the model for every optional nutrient, nullable", () => {
    const item = nutrientBackfillOutputJSONSchema.properties.foods.items;
    expect(item.required).toEqual([...OPTIONAL_NUTRIENTS]);
    for (const key of OPTIONAL_NUTRIENTS) expect(item.properties[key]).toEqual({ type: ["number", "null"] });
  });
});
