import { z } from "zod";
import { OPTIONAL_NUTRIENTS, VoiceNutritionSchema, type OptionalNutrient } from "./voiceLogging";

// The one-line read on a day's nutrition shown on the Home Nutrients card. The phone
// sends the day's foods after a log changes; the API answers with one short insight.
export const MAX_INSIGHT_FOODS = 60;
export const MAX_INSIGHT_LENGTH = 120;

const clip = (value: unknown, limit: number) => typeof value === "string" ? value.slice(0, limit) : value;
const amount = z.number().finite().min(0).max(100000);

const InsightFoodSchema = z.preprocess((value) => {
  if (!value || typeof value !== "object" || Array.isArray(value)) return value;
  const food = value as Record<string, unknown>;
  return { ...food, mealTitle: clip(food.mealTitle, 200), name: clip(food.name, 200), portion: clip(food.portion, 200) };
}, z.object({
  mealTitle: z.string().trim().max(200),
  name: z.string().trim().min(1).max(200),
  portion: z.string().trim().min(1).max(200),
  nutrition: VoiceNutritionSchema
}).strict());

export const NutritionInsightRequestSchema = z.object({
  requestID: z.string().uuid(),
  date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  /** The day is still going, so what is missing may still come. */
  inProgress: z.boolean(),
  target: z.object({ calories: amount, proteinG: amount, fatG: amount, carbsG: amount }).strict().nullable(),
  foods: z.array(InsightFoodSchema).min(1).max(MAX_INSIGHT_FOODS)
}).strict();

export const NutritionInsightResultSchema = z.object({
  insight: z.string(),
  tone: z.enum(["good", "watch"])
}).strict();

export type NutritionInsightRequest = z.infer<typeof NutritionInsightRequestSchema>;
export type NutritionInsightResult = z.infer<typeof NutritionInsightResultSchema>;

/** Day totals for the model: a nutrient is summed over the foods that know it, null when none do. */
export function insightTotals(input: NutritionInsightRequest) {
  const sum = (key: "calories" | "proteinG" | "fatG" | "carbsG") => input.foods.reduce((total, food) => total + food.nutrition[key], 0);
  const optional = Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => {
    const known = input.foods.map((food) => food.nutrition[key]).filter((value): value is number => value !== null);
    return [key, known.length ? Math.round(known.reduce((a, b) => a + b, 0) * 10) / 10 : null];
  })) as Record<OptionalNutrient, number | null>;
  return { calories: sum("calories"), proteinG: sum("proteinG"), fatG: sum("fatG"), carbsG: sum("carbsG"), ...optional };
}

/** One line of plain text: collapses whitespace, drops wrapping quotes and a trailing period. */
export function validateNutritionInsight(value: unknown): NutritionInsightResult {
  const result = NutritionInsightResultSchema.parse(value);
  const insight = result.insight.replace(/\s+/g, " ").trim().replace(/^["'“”]+|["'“”]+$/g, "").replace(/\.$/, "").trim();
  if (!insight) throw new Error("The nutrition insight was empty");
  return { insight: insight.slice(0, MAX_INSIGHT_LENGTH), tone: result.tone };
}

export const nutritionInsightOutputJSONSchema = {
  type: "object", additionalProperties: false, required: ["insight", "tone"],
  properties: {
    insight: { type: "string" },
    tone: { type: "string", enum: ["good", "watch"] }
  }
};
