import { z } from "zod";

const number = z.number().finite().min(0).max(100000);
export const MAX_MEAL_PHOTOS = 10;
export const MAX_MEAL_PHOTO_BYTES = 1024 * 1024;
const maxPhotoBase64 = 4 * Math.ceil(MAX_MEAL_PHOTO_BYTES / 3);
export const MAX_MEAL_REQUEST_BYTES = MAX_MEAL_PHOTOS * maxPhotoBase64 + 128 * 1024;

export const MealPhotoSchema = z.object({
  mimeType: z.enum(["image/jpeg", "image/png"]),
  base64: z.string().min(1).max(maxPhotoBase64).base64()
}).strict().superRefine((photo, ctx) => {
  const padding = photo.base64.endsWith("==") ? 2 : photo.base64.endsWith("=") ? 1 : 0;
  if (photo.base64.length * 3 / 4 - padding > MAX_MEAL_PHOTO_BYTES) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Each photo must be 1 MB or smaller" });
  }
  const signature = photo.mimeType === "image/jpeg" ? "/9j/" : "iVBORw0KGgo";
  if (!photo.base64.startsWith(signature)) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Photo content does not match its image format" });
  }
});

const mealPhotos = z.preprocess((value, ctx) => {
  // Reject the collection before Zod walks its elements; a larger photo-body
  // allowance must not turn an oversized array into millions of issues.
  if (Array.isArray(value) && value.length > MAX_MEAL_PHOTOS) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Add up to 10 photos per meal", fatal: true });
    return z.NEVER;
  }
  return value;
}, z.array(MealPhotoSchema).max(MAX_MEAL_PHOTOS));
export const voiceDateKey = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine((value) => {
  const date = new Date(`${value}T12:00:00Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}, "Invalid calendar date");
const dateKey = voiceDateKey;

export const CORE_NUTRIENTS = ["calories", "proteinG", "fatG", "carbsG"] as const;
// Optional per-food nutrients, in FDA Nutrition Facts units. null means unknown,
// never zero. Totals of a meal or day are only known when every food knows them.
export const OPTIONAL_NUTRIENTS = [
  "sugarG", "addedSugarG", "fiberG",
  "saturatedFatG", "transFatG", "monounsaturatedFatG", "polyunsaturatedFatG", "cholesterolMg",
  "sodiumMg", "potassiumMg", "calciumMg", "ironMg", "magnesiumMg", "phosphorusMg", "zincMg", "seleniumMcg",
  "vitaminAMcg", "vitaminCMg", "vitaminDMcg", "vitaminEMg", "vitaminKMcg",
  "thiaminMg", "riboflavinMg", "niacinMg", "vitaminB6Mg", "folateMcg", "vitaminB12Mcg", "cholineMg",
  "caffeineMg", "alcoholG"
] as const;
export const NUTRIENT_KEYS = [...CORE_NUTRIENTS, ...OPTIONAL_NUTRIENTS] as const;
export type OptionalNutrient = typeof OPTIONAL_NUTRIENTS[number];
export type NutrientKey = typeof NUTRIENT_KEYS[number];

// Older diaries and app versions omit the newer nutrients; missing means unknown.
const optionalNutrients = Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, number.nullable().default(null)])) as
  Record<OptionalNutrient, z.ZodDefault<z.ZodNullable<typeof number>>>;

export const VoiceNutritionSchema = z.object({
  calories: number,
  proteinG: number,
  fatG: number,
  carbsG: number,
  ...optionalNutrients
}).strict();

export const VoiceFoodSchema = z.object({
  name: z.string().trim().min(1).max(200),
  portion: z.string().trim().min(1).max(200),
  nutrition: VoiceNutritionSchema,
  ingredients: z.array(z.string().min(1).max(200)).max(30),
  source: z.enum(["estimated", "user_reported", "history"])
}).strict();

export const VoiceLogSchema = z.object({
  date: dateKey,
  title: z.string().trim().min(1).max(200),
  foods: z.array(VoiceFoodSchema).min(1).max(40),
  assumptions: z.array(z.string().min(1).max(500)).max(20)
}).strict();

const VoiceContextObjectSchema = VoiceLogSchema.extend({
  id: z.string().uuid(),
  revision: z.number().int().nonnegative()
});

const contextText = (value: unknown, limit: number) => typeof value === "string" ? value.slice(0, limit) : value;
const contextNotes = (value: unknown, count: number, length: number) =>
  Array.isArray(value) ? value.slice(0, count).map((note) => contextText(note, length)) : value;

// Stored/imported diary descriptions can exceed the AI context budget. Project a
// bounded copy at the API boundary; keep nutrition, identity, and result validation strict.
export const VoiceContextSchema = z.preprocess((value) => {
  if (!value || typeof value !== "object" || Array.isArray(value)) return value;
  const context = value as Record<string, unknown>;
  return {
    ...context,
    title: contextText(context.title, 200),
    assumptions: contextNotes(context.assumptions, 20, 500),
    foods: Array.isArray(context.foods) ? context.foods.map((value) => {
      if (!value || typeof value !== "object" || Array.isArray(value)) return value;
      const food = value as Record<string, unknown>;
      return { ...food, name: contextText(food.name, 200), portion: contextText(food.portion, 200),
        ingredients: contextNotes(food.ingredients, 30, 200),
        source: food.source === "imported_daily_estimate" ? "history" : food.source };
    }) : context.foods
  };
}, VoiceContextObjectSchema);

// A food snapshot, never a whole diary or an imported daily total. IDs identify
// the local meal revision and component; the API has no access to local storage.
export const HistoricalFoodSchema = z.object({
  id: z.string().min(1).max(100),
  date: dateKey,
  food: VoiceFoodSchema
}).strict();

const historyQueries = z.array(z.string().trim().min(1).max(200)).min(1).max(5);
export const FoodHistorySchema = z.object({
  phase: z.enum(["initial", "resolved"]),
  queries: z.array(z.string().trim().min(1).max(200)).max(5),
  matches: z.array(HistoricalFoodSchema).max(10)
}).strict().superRefine((value, ctx) => {
  if (value.phase === "initial" && (value.queries.length || value.matches.length)) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Initial requests cannot include food history" });
  }
  if (value.phase === "resolved" && !value.queries.length) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Resolved history requires a lookup query" });
  }
  if (new Set(value.matches.map((match) => match.id)).size !== value.matches.length) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Duplicate history match" });
  }
});

export const VoiceInterpretRequestSchema = z.object({
  requestID: z.string().uuid(),
  text: z.string().trim().max(8000),
  images: mealPhotos.optional(),
  selectedDate: dateKey,
  captureDate: dateKey,
  capturedAt: z.string().datetime({ offset: true }),
  timeZone: z.string().min(1).max(100).refine((value) => {
    try { new Intl.DateTimeFormat("en", { timeZone: value }); return true; } catch { return false; }
  }, "Invalid timezone"),
  target: VoiceContextSchema.nullable(),
  recentLogs: z.array(VoiceContextSchema).max(8),
  previousQuestion: z.string().max(1000).nullable(),
  history: FoodHistorySchema.optional(),
  // Set when the user tapped edit on one food: only target.foods[targetFoodIndex] may change.
  targetFoodIndex: z.number().int().min(0).max(39).nullable().optional()
}).strict().superRefine((value, ctx) => {
  if (!value.text && !value.images?.length) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "Add photos or describe your meal before sending" });
  }
  if (value.history && (value.recentLogs.length || value.previousQuestion !== null)) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, message: "History-enabled requests use only explicit lookup matches" });
  }
  if (value.targetFoodIndex != null && (!value.target || value.targetFoodIndex >= value.target.foods.length)) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, path: ["targetFoodIndex"], message: "The edited food is not in the target meal" });
  }
});

export const VoiceInterpretResultSchema = z.object({
  schemaVersion: z.literal(1),
  action: z.enum(["create", "update", "clarify", "lookup_history"]),
  logs: z.array(VoiceLogSchema).max(10),
  targetLogID: z.string().uuid().nullable(),
  expectedRevision: z.number().int().nonnegative().nullable(),
  question: z.string().min(1).max(1000).nullable(),
  historyQueries: historyQueries.nullable().optional()
}).strict().superRefine((value, ctx) => {
  const issue = (message: string) => ctx.addIssue({ code: z.ZodIssueCode.custom, message });
  if (value.action === "create" && (!value.logs.length || value.targetLogID !== null || value.expectedRevision !== null || value.question !== null)) issue("Invalid create result");
  if (value.action === "update" && (value.logs.length !== 1 || !value.targetLogID || value.expectedRevision === null || value.question !== null)) issue("Invalid update result");
  if (value.action === "clarify" && (value.logs.length || !value.question || value.targetLogID !== null || value.expectedRevision !== null)) issue("Invalid clarification result");
  if (value.action === "lookup_history" && (value.logs.length || !value.historyQueries || value.question !== null || value.targetLogID !== null || value.expectedRevision !== null)) issue("Invalid history lookup");
  if (value.action !== "lookup_history" && value.historyQueries != null) issue("Only lookups can request history");
});

export type VoiceNutrition = z.infer<typeof VoiceNutritionSchema>;
export type VoiceFood = z.infer<typeof VoiceFoodSchema>;
export type VoiceLog = z.infer<typeof VoiceLogSchema>;
export type VoiceInterpretRequest = z.infer<typeof VoiceInterpretRequestSchema>;
export type VoiceInterpretResult = z.infer<typeof VoiceInterpretResultSchema>;
export type HistoricalFood = z.infer<typeof HistoricalFoodSchema>;

export function validateVoiceResult(value: unknown, input: VoiceInterpretRequest): VoiceInterpretResult {
  const result = VoiceInterpretResultSchema.parse(value);
  if (result.action === "lookup_history" && input.history?.phase !== "initial") throw new Error("History lookup is not available in this phase");
  if (result.action === "clarify" && input.history) throw new Error("Food logging must not ask follow-up questions");
  if (input.target && result.action === "create") throw new Error("A correction cannot create a second meal");
  if (result.action === "update") {
    const candidates = input.target ? [input.target] : input.recentLogs;
    const target = candidates.find((candidate) => candidate.id === result.targetLogID);
    if (!target || target.revision !== result.expectedRevision) throw new Error("Unknown or stale correction target");
  }
  if (input.history && !input.target && result.action === "update") throw new Error("Reusing food must create a new meal");
  if (input.target && input.targetFoodIndex != null) {
    if (result.action !== "update" && result.action !== "lookup_history") throw new Error("A food edit must update the edited food");
    // The phone keeps every other food, so the replacement must still fit in one meal.
    if (result.action === "update" && input.target.foods.length - 1 + result.logs[0]!.foods.length > 40) throw new Error("Too many foods in the edited meal");
  }
  return result;
}

const nutritionProperties = Object.fromEntries(NUTRIENT_KEYS.map((key) => [key, {
  type: (OPTIONAL_NUTRIENTS as readonly string[]).includes(key) ? ["number", "null"] : "number"
}]));

export const voiceOutputJSONSchema = {
  type: "object", additionalProperties: false,
  required: ["schemaVersion", "action", "logs", "targetLogID", "expectedRevision", "question", "historyQueries"],
  properties: {
    schemaVersion: { type: "integer", enum: [1] },
    action: { type: "string", enum: ["create", "update", "clarify", "lookup_history"] },
    historyQueries: { type: ["array", "null"], items: { type: "string" } },
    targetLogID: { type: ["string", "null"] },
    expectedRevision: { type: ["integer", "null"] },
    question: { type: ["string", "null"] },
    logs: { type: "array", items: {
      type: "object", additionalProperties: false,
      required: ["date", "title", "foods", "assumptions"],
      properties: {
        date: { type: "string" }, title: { type: "string" }, assumptions: { type: "array", items: { type: "string" } },
        foods: { type: "array", items: {
          type: "object", additionalProperties: false,
          required: ["name", "portion", "nutrition", "ingredients", "source", "reuse"],
          properties: {
            name: { type: "string" }, portion: { type: "string" },
            source: { type: "string", enum: ["estimated", "user_reported", "history"] },
            ingredients: { type: "array", items: { type: "string" } },
            reuse: {
              anyOf: [{ type: "null" }, {
                type: "object", additionalProperties: false, required: ["id", "scale"],
                properties: { id: { type: "string" }, scale: { type: "number" } }
              }]
            },
            nutrition: { type: "object", additionalProperties: false, required: Object.keys(nutritionProperties), properties: nutritionProperties }
          }
        } }
      }
    } }
  }
};

// Every optional nutrient set to unknown; spread before known values.
export const UNKNOWN_NUTRIENTS = Object.freeze(Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, null]))) as
  Readonly<Record<OptionalNutrient, null>>;
