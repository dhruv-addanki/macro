import { existsSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { NUTRIENT_KEYS, OPTIONAL_NUTRIENTS, VoiceFoodSchema, diaryBatchOutputJSONSchema, voiceOutputJSONSchema } from "@macro/shared";

const food = { name: "Oatmeal", portion: "1 cup cooked", ingredients: [], source: "estimated" as const };

describe("full nutrient storage", () => {
  it("asks the model for every nutrient on every food, nullable beyond the macros", () => {
    const nutrition = voiceOutputJSONSchema.properties.logs.items.properties.foods.items.properties.nutrition;
    expect(nutrition.required).toEqual([...NUTRIENT_KEYS]);
    for (const key of OPTIONAL_NUTRIENTS) expect(nutrition.properties[key]).toEqual({ type: ["number", "null"] });
    for (const key of ["calories", "proteinG", "fatG", "carbsG"]) expect(nutrition.properties[key]).toEqual({ type: "number" });
    expect(diaryBatchOutputJSONSchema.properties.logs).toBe(voiceOutputJSONSchema.properties.logs);
  });

  it("reads older stored foods without the newer nutrients as unknown, not zero", () => {
    const parsed = VoiceFoodSchema.parse({ ...food, nutrition: { calories: 150, proteinG: 5, fatG: 3, carbsG: 27, sugarG: 1, fiberG: 4, sodiumMg: 115 } });
    expect(parsed.nutrition.fiberG).toBe(4);
    expect(parsed.nutrition.potassiumMg).toBeNull();
    expect(parsed.nutrition.vitaminDMcg).toBeNull();
    expect(Object.keys(parsed.nutrition).sort()).toEqual([...NUTRIENT_KEYS].sort());
  });

  it("rejects unknown or negative nutrients", () => {
    const base = { calories: 150, proteinG: 5, fatG: 3, carbsG: 27 };
    expect(() => VoiceFoodSchema.parse({ ...food, nutrition: { ...base, omega3G: 1 } })).toThrow();
    expect(() => VoiceFoodSchema.parse({ ...food, nutrition: { ...base, ironMg: -1 } })).toThrow();
  });

  // The API's Docker build has no iOS sources, so this runs only from a full checkout.
  const swiftContracts = new URL("../../../../ios/Macro/Models/AIContracts.swift", import.meta.url);
  it.skipIf(!existsSync(swiftContracts))("keeps the iOS nutrient list in step with the API", () => {
    const swift = readFileSync(swiftContracts, "utf8");
    const cases = swift.match(/enum OptionalNutrient[^{]*\{\s*case ([^\n]+)/)?.[1]?.split(",").map((name) => name.trim());
    expect(cases).toEqual([...OPTIONAL_NUTRIENTS]);
  });
});
