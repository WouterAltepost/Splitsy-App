// The Claude call: photo in, measurements out. It measures only; score.ts decides the score.
// Uses structured outputs (output_config.format) rather than a forced tool call, because
// the default model, Claude Sonnet 5.5, rejects forced tool_choice.

import Anthropic from "@anthropic-ai/sdk";
import { DEFAULT_EFFORT, DEFAULT_MODEL, MODEL_MAX_RETRIES, MODEL_MAX_TOKENS, MODEL_TIMEOUT_MS } from "./config.ts";
import { ISSUES, type Measurements, parseMeasurements } from "./score.ts";

const EFFORTS = ["low", "medium", "high", "xhigh", "max"] as const;
type Effort = (typeof EFFORTS)[number];

/** Why a measurement couldn't be made. Every kind ends as a `failed` scan, never a rejection. */
export class MeasureError extends Error {
  constructor(
    readonly kind: "timeout" | "unavailable" | "refusal" | "truncated" | "invalid_output",
    message: string,
  ) {
    super(message);
    this.name = "MeasureError";
  }
}

export interface MeasureResult {
  measurements: Measurements;
  /** The model that actually answered (can differ from the requested one after a fallback). */
  model: string;
}

/** SPEC 5.2's `report_measurements` schema, as a structured-output format. Range limits are checked in score.ts. */
const nullableNumber = (description: string) => ({ anyOf: [{ type: "number" }, { type: "null" }], description });

export const MEASUREMENT_SCHEMA = {
  type: "object",
  properties: {
    is_stout_pint: { type: "boolean", description: "The photo shows a pint glass of stout (dark body, cream head)" },
    glass_fully_visible: { type: "boolean", description: "The whole glass, rim to base, is inside the frame" },
    g_logo_visible: { type: "boolean", description: "A large letter G is printed on the glass and clearly visible" },
    g_top_y: nullableNumber("Top edge of the G letter"),
    g_bottom_y: nullableNumber("Bottom edge of the G letter"),
    glass_rim_y: nullableNumber("Top rim of the glass"),
    glass_base_y: nullableNumber("Bottom of the liquid / inside base of the glass"),
    boundary_y: nullableNumber(
      "Line where dark stout meets the cream head, measured at the horizontal center of the glass",
    ),
    confidence: { type: "number", description: "How sure you are of these measurements, from 0 to 1" },
    issues: { type: "array", items: { type: "string", enum: [...ISSUES] } },
  },
  required: [
    "is_stout_pint",
    "glass_fully_visible",
    "g_logo_visible",
    "g_top_y",
    "g_bottom_y",
    "glass_rim_y",
    "glass_base_y",
    "boundary_y",
    "confidence",
    "issues",
  ],
  additionalProperties: false,
} as const;

const SYSTEM_PROMPT = `You measure photos for a game about pouring stout. Measure only; do not judge or score anything.

The photo should show one pint glass of stout: a dark body with a cream-coloured head on top. The glass may have a large letter G printed on it. Report the vertical positions of a few lines as fractions of the image height: 0 is the very top edge of the image and 1 is the very bottom edge. Measure every line at the horizontal center of the glass, where it crosses the glass's vertical midline.

- g_top_y and g_bottom_y: the top and bottom edges of the printed letter G itself, not of any surrounding logo, harp or text.
- glass_rim_y: the top rim of the glass.
- glass_base_y: the bottom of the liquid, where it meets the inside base of the glass.
- boundary_y: the line where the dark stout meets the cream head. This is the line between dark and light inside the glass, not the top of the head and not the rim.

Rules:
- Return null for any line you cannot see clearly. A null is far better than a guess.
- is_stout_pint is false for anything that isn't a glass of stout: another drink, an empty glass, a screen, a drawing.
- g_logo_visible is true only when a letter G is printed on the glass and you can see it well enough to locate its top and bottom edges.
- glass_fully_visible is true only when both the rim and the base are inside the frame.
- confidence reflects how precise your line positions are: lower it for blur, darkness, glare, odd angles or a boundary that's hard to place.
- List every issue that applies; an empty list means none.
- If the photo shows several glasses, measure the most central, most in-focus one and add "multiple_glasses".`;

function effortFromEnv(): Effort {
  const value = Deno.env.get("SCORING_EFFORT");
  return (EFFORTS as readonly string[]).includes(value ?? "") ? (value as Effort) : DEFAULT_EFFORT;
}

export function scoringModel(): string {
  return Deno.env.get("SCORING_MODEL") || DEFAULT_MODEL;
}

// Created on first use, so a missing ANTHROPIC_API_KEY fails a scan instead of the whole function (preflight keeps working).
let client: Anthropic | undefined;

export async function measure(jpegBase64: string): Promise<MeasureResult> {
  let response: Anthropic.Beta.Messages.BetaMessage;
  try {
    client ??= new Anthropic({ timeout: MODEL_TIMEOUT_MS, maxRetries: MODEL_MAX_RETRIES });
    response = await client.beta.messages.create({
      model: scoringModel(),
      max_tokens: MODEL_MAX_TOKENS,
      // On a safety decline, the API re-runs the request on Anthropic's recommended fallback model.
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      system: SYSTEM_PROMPT,
      output_config: {
        effort: effortFromEnv(),
        format: { type: "json_schema", schema: MEASUREMENT_SCHEMA },
      },
      messages: [
        {
          role: "user",
          content: [
            { type: "image", source: { type: "base64", media_type: "image/jpeg", data: jpegBase64 } },
            { type: "text", text: "Measure this photo." },
          ],
        },
      ],
    });
  } catch (error) {
    // The SDK already retried timeouts, 429 and 5xx once (MODEL_MAX_RETRIES).
    if (error instanceof Anthropic.APIConnectionTimeoutError) {
      throw new MeasureError("timeout", "The model didn't answer in time");
    }
    if (error instanceof Anthropic.APIError) {
      throw new MeasureError("unavailable", `Anthropic API error ${error.status ?? "connection"}: ${error.message}`);
    }
    // For example a missing ANTHROPIC_API_KEY.
    throw new MeasureError("unavailable", error instanceof Error ? error.message : String(error));
  }

  if (response.stop_reason === "refusal") {
    throw new MeasureError("refusal", "The model declined to measure this photo");
  }
  if (response.stop_reason === "max_tokens") {
    throw new MeasureError("truncated", "The measurement was cut off");
  }

  const text = response.content.findLast((block) => block.type === "text");
  let parsed: unknown;
  try {
    parsed = text?.type === "text" ? JSON.parse(text.text) : undefined;
  } catch {
    parsed = undefined;
  }
  const measurements = parseMeasurements(parsed);
  if (!measurements) {
    throw new MeasureError("invalid_output", "The model's answer didn't match the measurement schema");
  }
  return { measurements, model: response.model };
}
