import { describe, expect, it, vi } from "vitest";
import { UNKNOWN_NUTRIENTS, parseDiaryBatchRequest, validateDiaryBatch, type DiaryBatchRequest, type DiaryBatchResult } from "@macro/shared";
import { buildVoiceServer } from "../aiServer";
import { diaryBatchPrompt } from "../modules/ai/prompts/diaryBatch";

const env = { key: "", token: "test-token-long-enough-for-local-only", host: "127.0.0.1", port: 4001, model: "test", transcriptionModel: "test", effort: "xhigh" as const, production: false, clientHashes: {}, dailyLimit: 60, usageFile: undefined };
const headers = { authorization: `Bearer ${env.token}` };
const url = "/v2/meals/interpret";
const requestID = "e069b60a-1d77-4833-9215-901ee957e88c";
const mealID = "d093afff-e267-42d0-ab1d-06bd01040176";
const date = "2026-11-29";
const query = { search: "sandwich", date, latest: false };
const match = { id: mealID, revision: 3, date, title: "Lunch", foods: [{ name: "Sandwich", portion: "1", calories: 400 }, { name: "Soup", portion: "1 bowl", calories: 175 }] };
const initial = parseDiaryBatchRequest({
  requestID, text: "Log a banana today, and remove my sandwich from yesterday's lunch.",
  selectedDate: "2026-11-30", captureDate: "2026-11-30", capturedAt: "2026-11-30T19:00:00Z", timeZone: "UTC",
  target: null, recentLogs: [], previousQuestion: null, history: { phase: "initial", queries: [], matches: [] },
  editContext: { phase: "initial", groups: [] }
});
const resolved: DiaryBatchRequest = { ...initial, requestID: "b0525275-afb1-46a6-a6d7-ddabc491ac70", editContext: { phase: "resolved", groups: [{ query, matches: [match], truncated: false }] } };
const empty: DiaryBatchResult = { schemaVersion: 2, action: "batch", logs: [], edits: [], editQueries: null, historyQueries: null, question: null };
const remove = { kind: "remove" as const, index: 0, portion: null, scale: null, nutrient: null, value: null, food: null };
const edit = { mealID, revision: 3, deleteMeal: false, changes: [remove] };
const food = { name: "Banana", portion: "1", ingredients: [], source: "estimated" as const,
  nutrition: { ...UNKNOWN_NUTRIENTS, calories: 105, proteinG: 1.3, fatG: 0.4, carbsG: 27, sugarG: null, fiberG: null, sodiumMg: null } };
const result: DiaryBatchResult = { ...empty, logs: [{ date: initial.selectedDate, title: "Banana", foods: [food], assumptions: [] }], edits: [edit] };

describe("compound diary interpretation", () => {
  it("authenticates, resolves once, and deduplicates a mixed add/edit request", async () => {
    const interpretBatch = vi.fn(async (input: DiaryBatchRequest): Promise<DiaryBatchResult> => input.editContext.phase === "initial"
      ? { ...empty, action: "lookup_history", editQueries: [query] } : result);
    const app = await buildVoiceServer({ env, ai: { interpretBatch, interpret: async () => { throw new Error("Legacy route called"); }, transcribe: async () => "Meal" } });
    try {
      const send = (payload: DiaryBatchRequest) => app.inject({ method: "POST", url, headers, payload });
      expect((await app.inject({ method: "POST", url, payload: initial })).statusCode).toBe(401);
      expect((await send(initial)).json().editQueries).toEqual([query]);
      expect((await send(resolved)).json()).toEqual(result);
      expect((await send(resolved)).json()).toEqual(result);
      expect((await send({ ...resolved, text: "Different prompt" })).statusCode).toBe(409);
      expect(interpretBatch).toHaveBeenCalledTimes(2);
    } finally { await app.close(); }
  });

  it.each([{ matches: [] }, { matches: [match, { ...match, id: requestID }] }])("asks for clarification rather than dropping a missing or ambiguous edit", async ({ matches }) => {
    const interpretBatch = vi.fn(async () => result);
    const app = await buildVoiceServer({ env, ai: { interpretBatch, interpret: async () => { throw new Error("Legacy route called"); }, transcribe: async () => "Meal" } });
    try {
      const response = await app.inject({ method: "POST", url, headers,
        payload: { ...resolved, editContext: { phase: "resolved", groups: [{ query, matches, truncated: false }] } } });
      expect(response.statusCode).toBe(200);
      expect(response.json()).toMatchObject({ action: "clarify", logs: [], edits: [], question: expect.any(String) });
      expect(interpretBatch).not.toHaveBeenCalled();
    } finally { await app.close(); }
  });

  it("rejects stale and unknown targets, duplicate indices, omitted edits and repeated lookups", () => {
    expect(() => validateDiaryBatch(result, initial)).toThrow();
    expect(() => validateDiaryBatch({ ...result, edits: [{ ...edit, mealID: requestID }] }, resolved)).toThrow();
    expect(() => validateDiaryBatch({ ...result, edits: [{ ...edit, revision: 2 }] }, resolved)).toThrow();
    expect(() => validateDiaryBatch({ ...result, edits: [{ ...edit, changes: [{ ...remove, index: 2 }] }] }, resolved)).toThrow();
    expect(() => validateDiaryBatch({ ...result, edits: [{ ...edit, changes: [remove, remove] }] }, resolved)).toThrow();
    expect(() => validateDiaryBatch({ ...result, edits: [] }, resolved)).toThrow();
    expect(() => validateDiaryBatch({ ...empty, action: "lookup_history", editQueries: [query] }, resolved)).toThrow();
    expect(() => validateDiaryBatch({ ...result, question: "Which one?" }, resolved)).toThrow();
  });

  it("allows a one-call new meal and a combined lookup for reuse and edits", () => {
    expect(validateDiaryBatch({ ...result, edits: [] }, initial).logs).toHaveLength(1);
    expect(validateDiaryBatch({ ...empty, action: "lookup_history", editQueries: [query], historyQueries: ["garlic bread"] }, initial).historyQueries).toEqual(["garlic bread"]);
    expect(diaryBatchPrompt(initial)).toContain("backdated addition, not an edit");
    expect(diaryBatchPrompt(resolved)).toContain("Do not return lookup_history again");
  });
});
