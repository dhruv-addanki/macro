import { describe, expect, it, vi } from "vitest";
import { UNKNOWN_NUTRIENTS, MAX_MEAL_PHOTO_BYTES, MAX_MEAL_REQUEST_BYTES, type VoiceInterpretRequest, type VoiceInterpretResult } from "@macro/shared";
import { buildVoiceServer } from "../aiServer";

const env = { key: "", token: "test-token-long-enough-for-local-only", host: "127.0.0.1", port: 4001, model: "gpt-6-luna", transcriptionModel: "gpt-transcribe", effort: "xhigh" as const, production: false, clientHashes: {}, dailyLimit: 60, usageFile: undefined };
const headers = { authorization: `Bearer ${env.token}` };
const image = { mimeType: "image/png" as const, base64: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jP1sAAAAASUVORK5CYII=" };
const input: VoiceInterpretRequest = { requestID: "e069b60a-1d77-4833-9215-901ee957e88c", text: "", images: [image], selectedDate: "2026-11-29", captureDate: "2026-11-29", capturedAt: "2026-11-29T19:00:00Z", timeZone: "America/New_York", target: null, recentLogs: [], previousQuestion: null, history: { phase: "initial", queries: [], matches: [] } };
const response: VoiceInterpretResult = { schemaVersion: 1, action: "create", targetLogID: null, expectedRevision: null, question: null, logs: [{ date: input.selectedDate, title: "Yogurt", assumptions: ["One labeled serving"], foods: [{ name: "Yogurt", portion: "170 g", ingredients: [], source: "user_reported", nutrition: { ...UNKNOWN_NUTRIENTS, calories: 100, proteinG: 17, fatG: 0, carbsG: 8, sugarG: null, fiberG: null, sodiumMg: null } }] }] };

describe("photo and voice context", () => {
  it.each(["", "Two servings of the yogurt in the photo"])("accepts photos with optional voice/text (%s)", async (text) => {
    const interpret = vi.fn(async () => response);
    const app = await buildVoiceServer({ env, ai: { interpret, transcribe: async () => "A meal" } });
    try {
      const result = await app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload: { ...input, text } });
      expect(result.statusCode).toBe(200);
      expect(interpret).toHaveBeenCalledWith({ ...input, text });
    } finally { await app.close(); }
  });

  it("rejects empty context, over-limit photos, malformed base64, MIME mismatches and remote URLs", async () => {
    const interpret = vi.fn(async () => response);
    const app = await buildVoiceServer({ env, ai: { interpret, transcribe: async () => "A meal" } });
    try {
      const invalid = [
        { ...input, text: " \n ", images: [] },
        { ...input, images: undefined },
        { ...input, images: Array(11).fill(image) },
        { ...input, images: Array(50000).fill(null) },
        { ...input, images: [{ ...image, base64: "not an image" }] },
        { ...input, images: [{ ...image, mimeType: "image/jpeg" }] },
        { ...input, images: [{ ...image, mimeType: "image/svg+xml" }] },
        { ...input, images: [{ url: "http://127.0.0.1/private" }] },
        { ...input, images: [{ ...image, base64: Buffer.concat([Buffer.from(image.base64, "base64"), Buffer.alloc(MAX_MEAL_PHOTO_BYTES)]).toString("base64") }] }
      ];
      for (const payload of invalid) {
        expect((await app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload })).statusCode).toBe(422);
      }
      expect(interpret).not.toHaveBeenCalled();
    } finally { await app.close(); }
  });

  it("accepts ten maximum-size photos and rejects oversized request bodies", async () => {
    const data = Buffer.alloc(MAX_MEAL_PHOTO_BYTES);
    Buffer.from(image.base64, "base64").copy(data);
    const images = Array(10).fill({ ...image, base64: data.toString("base64") });
    const app = await buildVoiceServer({ env, ai: { interpret: async () => response, transcribe: async () => "A meal" } });
    try {
      expect((await app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload: { ...input, images } })).statusCode).toBe(200);
      expect((await app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload: { ...input, text: "x".repeat(MAX_MEAL_REQUEST_BYTES) } })).statusCode).toBe(413);
      expect((await app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload: { ...input, recentLogs: Array(50000).fill(null) } })).statusCode).toBe(413);
    } finally { await app.close(); }
  });

  it("protects photo payloads with authentication and includes images in idempotency checks", async () => {
    const interpret = vi.fn(async () => response);
    const app = await buildVoiceServer({ env, ai: { interpret, transcribe: async () => "A meal" } });
    try {
      expect((await app.inject({ method: "POST", url: "/v1/meals/interpret", payload: input })).statusCode).toBe(401);
      const send = (payload: VoiceInterpretRequest) => app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload });
      expect((await send(input)).statusCode).toBe(200);
      expect((await send(input)).statusCode).toBe(200);
      expect((await send({ ...input, images: [image, image] })).statusCode).toBe(409);
      expect(interpret).toHaveBeenCalledTimes(1);
    } finally { await app.close(); }
  });

  it("keeps images attached through explicit food-history resolution and retries", async () => {
    const interpret = vi.fn(async (request: VoiceInterpretRequest) => request.history?.phase === "initial"
      ? { ...response, action: "lookup_history" as const, logs: [], historyQueries: ["yogurt"] } : response);
    const app = await buildVoiceServer({ env, ai: { interpret, transcribe: async () => "A meal" } });
    try {
      const send = (payload: VoiceInterpretRequest) => app.inject({ method: "POST", url: "/v1/meals/interpret", headers, payload });
      expect((await send({ ...input, text: "The same yogurt as last time, with this label" })).json().action).toBe("lookup_history");
      const resolved = { ...input, requestID: "bb865375-11f1-4a35-867f-a4b62cff4aac", history: { phase: "resolved" as const, queries: ["yogurt"], matches: [] } };
      expect((await send(resolved)).statusCode).toBe(200);
      expect((await send(resolved)).statusCode).toBe(200);
      expect(interpret.mock.calls[1]?.[0].images).toEqual([image]);
      expect(interpret).toHaveBeenCalledTimes(2);
    } finally { await app.close(); }
  });
});
