import OpenAI from "openai";
import { DiaryBatchModelSchema, diaryBatchOutputJSONSchema, insightTotals, nutrientBackfillOutputJSONSchema, nutritionInsightOutputJSONSchema, validateDiaryBatch, validateNutrientBackfill, validateNutritionInsight, voiceOutputJSONSchema,
  type DiaryBatchRequest, type DiaryBatchResult, type NutrientBackfillRequest, type NutrientBackfillResult, type NutritionInsightRequest, type NutritionInsightResult, type VoiceInterpretRequest, type VoiceInterpretResult } from "@macro/shared";
import type { VoiceEnv } from "../../lib/voiceEnv";
import { foodEditInstructions, voiceLoggingPrompt } from "./prompts/voiceLogging.v1";
import { foodHistoryInstructions, resolveFoodHistory, resolveHistoricalLogs } from "./foodHistory";
import { diaryBatchPrompt } from "./prompts/diaryBatch";
import { nutrientBackfillPrompt } from "./prompts/nutrientBackfill";
import { nutritionInsightPrompt } from "./prompts/nutritionInsight";

export interface VoiceAI {
  interpret(input: VoiceInterpretRequest): Promise<VoiceInterpretResult>;
  interpretBatch?(input: DiaryBatchRequest): Promise<DiaryBatchResult>;
  fillNutrients?(input: NutrientBackfillRequest): Promise<NutrientBackfillResult>;
  nutritionInsight?(input: NutritionInsightRequest): Promise<NutritionInsightResult>;
  transcribe(data: Buffer, filename: string, mime: string): Promise<string>;
}

export function createVoiceAI(env: VoiceEnv): VoiceAI {
  const client = env.key ? new OpenAI({ apiKey: env.key, timeout: 120000, maxRetries: 1 }) : null;
  const configured = () => {
    if (!client) throw Object.assign(new Error("Add OPENAI_API_KEY to apps/api/.env.voice and restart the proxy."), { statusCode: 503, code: "openai_not_configured" });
    return client;
  };
  async function propose(input: VoiceInterpretRequest | DiaryBatchRequest | NutrientBackfillRequest | Record<string, unknown>, prompt: string, name: string, schema: Record<string, unknown>, maxOutputTokens = 12000, effort = env.effort) {
      const { images = [], ...context } = input as { images?: VoiceInterpretRequest["images"] };
      const response = await configured().responses.create({
        model: env.model, reasoning: { effort }, max_output_tokens: maxOutputTokens,
        store: false,
        input: [
          { role: "system", content: prompt },
          { role: "user", content: [
            { type: "input_text", text: JSON.stringify(context) },
            ...images.map((image) => ({
              type: "input_image" as const, detail: "high" as const,
              image_url: `data:${image.mimeType};base64,${image.base64}`
            }))
          ] }
        ],
        text: { format: { type: "json_schema", name, strict: true, schema } }
      });
      if (!response.output_text) throw Object.assign(new Error("The model did not return a complete food estimate. Try again or enter it manually."), { statusCode: 502 });
      return JSON.parse(response.output_text) as unknown;
  }
  return {
    async interpret(input) {
      return resolveFoodHistory(await propose(input, voiceLoggingPrompt + "\n" + foodHistoryInstructions(input) + foodEditInstructions(input), "meal_diary_proposal", voiceOutputJSONSchema), input);
    },
    async interpretBatch(input) {
      const result = DiaryBatchModelSchema.parse(await propose(input, diaryBatchPrompt(input), "meal_diary_batch", diaryBatchOutputJSONSchema));
      return validateDiaryBatch({ ...result, logs: resolveHistoricalLogs(result.logs, input) }, input);
    },
    async fillNutrients(input) {
      // Ten foods of thirty nutrients each need more room than one meal. Low effort keeps
      // each batch well inside the phone's request timeout; the macros are already fixed.
      return validateNutrientBackfill(await propose(input, nutrientBackfillPrompt, "nutrient_backfill", nutrientBackfillOutputJSONSchema,
        24000, env.effort === "none" ? "none" : "low"), input);
    },
    async nutritionInsight(input) {
      // A short line needs little reasoning; low effort keeps it quick and cheap.
      const { requestID: _requestID, ...day } = input;
      return validateNutritionInsight(await propose({ ...day, totals: insightTotals(input) }, nutritionInsightPrompt, "nutrition_insight",
        nutritionInsightOutputJSONSchema, 4000, env.effort === "none" ? "none" : "low"));
    },
    async transcribe(data, filename, mime) {
      const file = await OpenAI.toFile(data, filename, { type: mime });
      const response = await configured().audio.transcriptions.create({
        model: env.transcriptionModel, file,
        prompt: "A person describing meals, quantities, nutrition labels and corrections. Common foods include dal, roti, paneer, khichdi, hummus, pesto and rice. Preserve their corrections and numbers."
      });
      const text = response.text.trim();
      if (!text) throw Object.assign(new Error("No speech was detected. Try recording again or type your meal."), { statusCode: 422 });
      return text;
    }
  };
}
