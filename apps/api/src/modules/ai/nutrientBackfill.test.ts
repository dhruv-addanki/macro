import { beforeEach, describe, expect, it, vi } from "vitest";
import { createVoiceAI } from "./voiceLogging";
import { OPTIONAL_NUTRIENTS, UNKNOWN_NUTRIENTS } from "@macro/shared";

const { create } = vi.hoisted(() => ({ create: vi.fn() }));
vi.mock("openai", () => ({ default: class { responses = { create }; } }));
const env = { key: "test-not-a-real-key", token: "test-token-long-enough", host: "127.0.0.1", port: 4001, model: "gpt-6-luna", transcriptionModel: "gpt-transcribe", effort: "xhigh" as const, production: false, clientHashes: {}, dailyLimit: 60, usageFile: undefined };
const food = { mealTitle: "Lunch", name: "Chicken burrito", portion: "1 large", ingredients: [], nutrition: { ...UNKNOWN_NUTRIENTS, calories: 900, proteinG: 45, fatG: 30, carbsG: 100 } };
const estimate = Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, 2]));

describe("nutrient backfill model request", () => {
  beforeEach(() => { create.mockReset(); create.mockResolvedValue({ output_text: JSON.stringify({ foods: [estimate] }) }); });

  it("sends the logged foods as data with a strict schema and keeps logging's settings untouched", async () => {
    const ai = createVoiceAI(env);
    const result = await ai.fillNutrients!({ requestID: "0b8f7c1e-6f0a-4b8a-9a43-0e0c3b4b0a11", foods: [food] });
    expect(result.foods[0]!.ironMg).toBe(2);
    const request = create.mock.calls[0]![0];
    expect(request.store).toBe(false);
    expect(request.reasoning.effort).toBe("low");
    expect(request.text.format).toMatchObject({ type: "json_schema", name: "nutrient_backfill", strict: true });
    expect(request.input[0].content).toContain("The logged calories, protein, fat and carbs are fixed facts");
    expect(JSON.parse(request.input[1].content[0].text).foods[0].name).toBe("Chicken burrito");
    expect(request.input[1].content).toHaveLength(1);
  });
});
