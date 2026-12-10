import { z } from "zod";
import { OPTIONAL_NUTRIENTS, VoiceNutritionSchema, type OptionalNutrient } from "./voiceLogging";

// One-time fill of the optional nutrients for foods logged before they existed.
// The phone sends each food as logged; the API returns only optional nutrients,
// never new calories or macros, and never replaces a value the food already knows.
export const MAX_BACKFILL_FOODS = 10;

const clip = (value: unknown, limit: number) => typeof value === "string" ? value.slice(0, limit) : value;

const BackfillFoodSchema = z.preprocess((value) => {
  if (!value || typeof value !== "object" || Array.isArray(value)) return value;
  const food = value as Record<string, unknown>;
  return { ...food, mealTitle: clip(food.mealTitle, 200), name: clip(food.name, 200), portion: clip(food.portion, 200),
    ingredients: Array.isArray(food.ingredients) ? food.ingredients.slice(0, 30).map((item) => clip(item, 200)) : food.ingredients };
}, z.object({
  mealTitle: z.string().trim().max(200),
  name: z.string().trim().min(1).max(200),
  portion: z.string().trim().min(1).max(200),
  ingredients: z.array(z.string().max(200)).max(30),
  nutrition: VoiceNutritionSchema
}).strict());

export const NutrientBackfillRequestSchema = z.object({
  requestID: z.string().uuid(),
  foods: z.array(BackfillFoodSchema).min(1).max(MAX_BACKFILL_FOODS)
}).strict();

const nutrientValue = z.number().finite().min(0).max(100000).nullable();
export const BackfillNutrientsSchema = z.object(
  Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, nutrientValue])) as Record<OptionalNutrient, typeof nutrientValue>
).strict();

export const NutrientBackfillResultSchema = z.object({
  foods: z.array(BackfillNutrientsSchema)
}).strict();

export type NutrientBackfillRequest = z.infer<typeof NutrientBackfillRequestSchema>;
export type BackfillNutrients = z.infer<typeof BackfillNutrientsSchema>;
export type NutrientBackfillResult = z.infer<typeof NutrientBackfillResultSchema>;

/** Checks the model's answer lines up with the request and keeps every value the food already had. */
export function validateNutrientBackfill(value: unknown, input: NutrientBackfillRequest): NutrientBackfillResult {
  const result = NutrientBackfillResultSchema.parse(value);
  if (result.foods.length !== input.foods.length) throw new Error("The nutrient estimate did not cover every food");
  return {
    foods: result.foods.map((estimate, index) => {
      const known = input.foods[index]!.nutrition;
      return Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, known[key] ?? estimate[key]])) as BackfillNutrients;
    })
  };
}

export const nutrientBackfillOutputJSONSchema = {
  type: "object", additionalProperties: false, required: ["foods"],
  properties: {
    foods: { type: "array", items: {
      type: "object", additionalProperties: false, required: [...OPTIONAL_NUTRIENTS],
      properties: Object.fromEntries(OPTIONAL_NUTRIENTS.map((key) => [key, { type: ["number", "null"] }]))
    } }
  }
};
