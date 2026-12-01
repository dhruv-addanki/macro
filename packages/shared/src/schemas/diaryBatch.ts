import { z } from "zod";
import { VoiceFoodSchema, VoiceInterpretRequestSchema, VoiceLogSchema, voiceDateKey, voiceOutputJSONSchema } from "./voiceLogging";

const shortText = z.string().trim().min(1).max(200);
const editQuery = z.object({ search: shortText.nullable(), date: voiceDateKey.nullable(), latest: z.boolean() }).strict()
  .refine((query) => query.search !== null || query.date !== null || query.latest, "Specify a meal, date, or latest entry");
const candidate = z.object({
  id: z.string().uuid(), revision: z.number().int().nonnegative(), date: voiceDateKey, title: shortText,
  foods: z.array(z.object({ name: shortText, portion: shortText, calories: z.number().min(0).max(100000) }).strict()).min(1).max(40)
}).strict();
const group = z.object({ query: editQuery, matches: z.array(candidate).max(3), truncated: z.boolean() }).strict();
const contextSchema = z.object({
  phase: z.enum(["initial", "resolved"]), groups: z.array(group).max(5), question: z.string().trim().min(1).max(500).optional()
}).strict();

export function parseDiaryBatchRequest(body: unknown) {
  if (!body || typeof body !== "object" || Array.isArray(body)) throw new z.ZodError([]);
  const { editContext, ...legacy } = body as Record<string, unknown>;
  const input = VoiceInterpretRequestSchema.parse(legacy);
  const context = contextSchema.parse(editContext);
  if (input.target || input.recentLogs.length || input.previousQuestion || !input.history ||
      (context.phase === "initial" && (context.groups.length || input.history.phase !== "initial")) ||
      (context.phase === "resolved" && !context.groups.length && input.history.phase !== "resolved")) {
    throw new z.ZodError([{ code: "custom", path: ["editContext"], message: "Invalid diary edit context" }]);
  }
  return { ...input, editContext: context };
}

export type DiaryBatchRequest = ReturnType<typeof parseDiaryBatchRequest>;

const nutrientNames = ["calories", "proteinG", "fatG", "carbsG", "sugarG", "fiberG", "sodiumMg"] as const;
const kinds = ["remove", "scale", "set_nutrient", "replace", "append"] as const;
const change = z.object({
  kind: z.enum(kinds), index: z.number().int().min(0).max(39).nullable(), portion: shortText.nullable(),
  scale: z.number().finite().positive().max(1000).nullable(), nutrient: z.enum(nutrientNames).nullable(),
  value: z.number().finite().min(0).max(100000).nullable(), food: VoiceFoodSchema.nullable()
}).strict().refine((c) => {
  if ((c.kind === "append") !== (c.index === null)) return false;
  if ((c.kind === "scale") !== (c.scale !== null && c.portion !== null)) return false;
  if (c.kind !== "scale" && (c.scale !== null || c.portion !== null)) return false;
  if ((c.kind === "set_nutrient") !== (c.nutrient !== null && c.value !== null)) return false;
  if (c.kind !== "set_nutrient" && (c.nutrient !== null || c.value !== null)) return false;
  return (c.kind === "replace" || c.kind === "append") === (c.food !== null) && c.food?.source !== "history";
});
const edit = z.object({
  mealID: z.string().uuid(), revision: z.number().int().nonnegative(), deleteMeal: z.boolean(), changes: z.array(change).max(40)
}).strict().refine((value) => value.deleteMeal === !value.changes.length);

const coreResult = z.object({
  schemaVersion: z.literal(2), action: z.enum(["batch", "lookup_history", "clarify"]),
  logs: z.array(VoiceLogSchema).max(10), edits: z.array(edit).max(5),
  editQueries: z.array(editQuery).max(5).nullable(), historyQueries: z.array(shortText).max(5).nullable(),
  question: z.string().trim().min(1).max(500).nullable()
}).strict();
const reuse = z.object({ id: shortText, scale: z.number().finite().positive().max(1000) }).strict();
export const DiaryBatchModelSchema = coreResult.extend({ logs: z.array(VoiceLogSchema.extend({
  foods: z.array(VoiceFoodSchema.extend({ reuse: reuse.nullable() })).min(1).max(40)
})).max(10) });
export type DiaryBatchResult = z.infer<typeof coreResult>;

export function batchLookupQuestion(input: DiaryBatchRequest): DiaryBatchResult | null {
  const unresolved = input.editContext.groups.find((group) => group.truncated || group.matches.length !== 1);
  if (!unresolved) return null;
  const label = unresolved.query.search?.slice(0, 60) ?? "that meal";
  const options = unresolved.matches.map((match) => `${match.title.slice(0, 55)} (${match.date})`);
  let question = `Which entry should I change for ${label}? Include the date and meal or food name.`;
  if (options.length === 0 && !unresolved.truncated) {
    question = `I couldn't find ${label} in your diary. Which date and food or meal name should I look for?`;
  } else if (!unresolved.truncated && options.length > 1) {
    question = `Which entry should I change for ${label}: ${options.join("; ")}?`;
  }
  return { schemaVersion: 2, action: "clarify", logs: [], edits: [], editQueries: null, historyQueries: null, question };
}

export function validateDiaryBatch(value: unknown, input: DiaryBatchRequest): DiaryBatchResult {
  const out = coreResult.parse(value);
  const groups = input.editContext.groups;
  const invalid = () => { throw new Error("Invalid diary batch or unavailable edit target"); };
  if (out.action === "lookup_history") {
    if (input.editContext.phase !== "initial" || out.logs.length || out.edits.length || out.question ||
        !((out.editQueries?.length ?? 0) + (out.historyQueries?.length ?? 0)) ||
        (out.editQueries !== null && !out.editQueries.length) || (out.historyQueries !== null && !out.historyQueries.length)) invalid();
    return out;
  }
  if (out.editQueries !== null || out.historyQueries !== null) invalid();
  if (out.action === "clarify") {
    if (!out.question || out.logs.length || out.edits.length) invalid();
    return out;
  }
  if (out.question || !(out.logs.length + out.edits.length)) invalid();
  const targets = new Set<string>();
  for (const patch of out.edits) {
    const key = patch.mealID.toLowerCase();
    if (targets.has(key)) invalid();
    targets.add(key);
    const match = groups.flatMap((g) => g.matches).find((m) => m.id.toLowerCase() === key && m.revision === patch.revision);
    if (!match) return invalid();
    const touched = new Set<number>();
    let count = match.foods.length;
    for (const c of patch.changes) {
      if (c.index !== null && (c.index >= match.foods.length || touched.has(c.index))) invalid();
      if (c.index !== null) touched.add(c.index);
      if (c.kind === "remove") count--;
      if (c.kind === "append") count++;
    }
    if (count > 40) invalid();
  }
  // Never apply only the additions when any requested edit was unresolved.
  if (groups.some((g) => g.truncated || g.matches.length !== 1 || !g.matches.some((m) => targets.has(m.id.toLowerCase())))) invalid();
  return out;
}

const object = <T extends Record<string, unknown>>(properties: T) => ({
  type: "object", additionalProperties: false, required: Object.keys(properties), properties
});
const list = (items: unknown) => ({ type: "array", items });
const optional = (value: unknown) => ({ anyOf: [value, { type: "null" }] });
const string = { type: "string" }, integer = { type: "integer" }, numeric = { type: "number" }, bool = { type: "boolean" };
const { reuse: _reuse, ...foodProperties } = voiceOutputJSONSchema.properties.logs.items.properties.foods.items.properties;
const jsonChange = object({ kind: { ...string, enum: kinds }, index: optional(integer), portion: optional(string),
  scale: optional(numeric), nutrient: optional({ ...string, enum: nutrientNames }), value: optional(numeric), food: optional(object(foodProperties)) });
export const diaryBatchOutputJSONSchema = object({
  schemaVersion: { ...integer, enum: [2] }, action: { ...string, enum: ["batch", "lookup_history", "clarify"] },
  logs: voiceOutputJSONSchema.properties.logs,
  edits: list(object({ mealID: string, revision: integer, deleteMeal: bool, changes: list(jsonChange) })),
  editQueries: optional(list(object({ search: optional(string), date: optional(string), latest: bool }))),
  historyQueries: optional(list(string)), question: optional(string)
});
