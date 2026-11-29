import { beforeEach, describe, expect, it, vi } from "vitest";
import { createVoiceAI } from "./voiceLogging";
import type { VoiceInterpretRequest } from "@macro/shared";

const { create } = vi.hoisted(() => ({ create: vi.fn() }));
vi.mock("openai", () => ({ default: class { responses = { create }; } }));
const env = { key: "test-not-a-real-key", token: "test-token-long-enough", host: "127.0.0.1", port: 4001, model: "gpt-6-luna", transcriptionModel: "gpt-transcribe", effort: "xhigh" as const, production: false, clientHashes: {}, dailyLimit: 60, usageFile: undefined };
const image = { mimeType: "image/jpeg" as const, base64: "/9j/AA==" };
const input: VoiceInterpretRequest = { requestID: "e069b60a-1d77-4833-9215-901ee957e88c", text: "Two servings", images: [image], selectedDate: "2026-11-29", captureDate: "2026-11-29", capturedAt: "2026-11-29T19:00:00Z", timeZone: "America/New_York", target: null, recentLogs: [], previousQuestion: null, history: { phase: "initial", queries: [], matches: [] } };
const output = { schemaVersion: 1, action: "create", logs: [{ date: input.selectedDate, title: "Yogurt", assumptions: [], foods: [{ name: "Yogurt", portion: "2 servings", ingredients: [], source: "estimated", reuse: null, nutrition: { calories: 200, proteinG: 34, fatG: 0, carbsG: 16, sugarG: null, fiberG: null, sodiumMg: null } }] }], targetLogID: null, expectedRevision: null, question: null, historyQueries: null };

describe("multimodal OpenAI request", () => {
  beforeEach(() => { create.mockReset(); create.mockResolvedValue({ output_text: JSON.stringify(output) }); });

  it("sends images as vision content, not base64 text, while retaining structured output and store:false", async () => {
    await createVoiceAI(env).interpret(input);
    const request = create.mock.calls[0]![0];
    expect(request.store).toBe(false);
    expect(request.text.format.type).toBe("json_schema");
    expect(request.text.format.strict).toBe(true);
    expect(request.input[1].content).toHaveLength(2);
    const [text, photo] = request.input[1].content;
    expect(text.type).toBe("input_text");
    expect(JSON.parse(text.text).text).toBe("Two servings");
    expect(JSON.parse(text.text)).not.toHaveProperty("images");
    expect(text.text).not.toContain(image.base64);
    expect(photo).toEqual({ type: "input_image", detail: "high", image_url: `data:image/jpeg;base64,${image.base64}` });
    expect(request.input[0].content).toContain("multiple views or a label and its food are not separate servings");
  });

  it("supports legacy text-only and photo-only inputs without changing result semantics", async () => {
    for (const request of [{ ...input, images: undefined }, { ...input, text: "" }]) {
      const result = await createVoiceAI(env).interpret(request);
      expect(result.action).toBe("create");
      expect(result.logs[0]?.foods[0]?.nutrition.calories).toBe(200);
    }
    expect(create.mock.calls[0]![0].input[1].content).toHaveLength(1);
    expect(create.mock.calls[1]![0].input[1].content).toHaveLength(2);
  });
});
