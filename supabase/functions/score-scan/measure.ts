// The Claude call: photo in, measurements out. It measures only; score.ts decides the score.
// Uses structured outputs (output_config.format) rather than a forced tool call, because
// the default model, Claude Sonnet 5.5, rejects forced tool_choice.
//
// The model reports pixel rows (its coordinates map 1:1 to the image's pixels up to 2576 px), which it places
// more precisely than fractions; they're converted to 0..1 fractions here, so everything downstream (score.ts,
// the stored `measurements`, the app's overlay) keeps working in fractions.

import Anthropic from "@anthropic-ai/sdk";
import { encodeBase64 } from "@std/encoding/base64";
import {
  DEFAULT_EFFORT,
  DEFAULT_MODEL,
  FALLBACK_PRICE,
  MODEL_MAX_RETRIES,
  MODEL_MAX_TOKENS,
  MODEL_PRICES,
  MODEL_TIMEOUT_MS,
} from "./config.ts";
import { ISSUES, type Measurements, parseMeasurements } from "./score.ts";

const EFFORTS = ["low", "medium", "high", "xhigh", "max"] as const;
type Effort = (typeof EFFORTS)[number];

/** Why a measurement couldn't be made. Every kind ends as a `failed` scan, never a rejection. */
export class MeasureError extends Error {
  constructor(
    readonly kind: "timeout" | "unavailable" | "refusal" | "truncated" | "invalid_output",
    message: string,
    /** What the call cost anyway (a refusal or a truncated answer is still billed); 0 without a response. */
    readonly cost_usd = 0,
  ) {
    super(message);
    this.name = "MeasureError";
  }
}

export interface MeasureResult {
  measurements: Measurements;
  /** The model that actually answered (can differ from the requested one after a fallback). */
  model: string;
  /** List-price cost of the call, for the monthly cap. */
  cost_usd: number;
}

/** List-price cost of one response, from its usage. Cache tokens are counted at the full input price (high side). */
export function responseCost(
  model: string,
  usage: { input_tokens: number; output_tokens: number; cache_creation_input_tokens?: number | null; cache_read_input_tokens?: number | null },
): number {
  const price = MODEL_PRICES[model] ?? FALLBACK_PRICE;
  const input = usage.input_tokens + (usage.cache_creation_input_tokens ?? 0) + (usage.cache_read_input_tokens ?? 0);
  return (input * price.input + usage.output_tokens * price.output) / 1e6;
}

/** SPEC 5.2's `report_measurements` schema in pixel rows, as a structured-output format. Range limits are checked in score.ts. */
const nullableNumber = (description: string) => ({ anyOf: [{ type: "number" }, { type: "null" }], description });

export const MEASUREMENT_SCHEMA = {
  type: "object",
  properties: {
    is_live_photo_of_real_glass: {
      type: "boolean",
      description:
        "The photo was taken of a real glass in front of the camera. False for a screenshot, a photo of a screen, or a photo of a printed photo",
    },
    is_stout_pint: { type: "boolean", description: "The photo shows a pint glass of stout (dark body, cream head)" },
    glass_fully_visible: { type: "boolean", description: "The whole glass, rim to base, is inside the frame" },
    g_logo_visible: { type: "boolean", description: "A large letter G is printed on the glass and clearly visible" },
    g_top_px: nullableNumber("Pixel row of the topmost point of the G letter"),
    g_bottom_px: nullableNumber("Pixel row of the bottommost point of the G letter"),
    glass_rim_px: nullableNumber("Pixel row of the top rim of the glass"),
    glass_base_px: nullableNumber("Pixel row of the bottom of the liquid / inside base of the glass"),
    boundary_px: nullableNumber(
      "Pixel row where dark stout meets the cream head, measured where that line crosses the G (or the glass's vertical midline without a G)",
    ),
    confidence: { type: "number", description: "How sure you are of these measurements, from 0 to 1" },
    issues: { type: "array", items: { type: "string", enum: [...ISSUES] } },
  },
  required: [
    "is_live_photo_of_real_glass",
    "is_stout_pint",
    "glass_fully_visible",
    "g_logo_visible",
    "g_top_px",
    "g_bottom_px",
    "glass_rim_px",
    "glass_base_px",
    "boundary_px",
    "confidence",
    "issues",
  ],
  additionalProperties: false,
} as const;

const SYSTEM_PROMPT = `You measure photos for a game about pouring stout. Measure only; do not judge or score anything.

The photo should show one pint glass of stout: a dark body with a cream-coloured head on top. The glass usually has a brand name printed across it, and the game is about its first letter, a large G. Report the vertical positions of a few lines as pixel rows of the image: row 0 is the very top edge and the last row is the bottom edge. The user message gives the image size.

- g_top_px and g_bottom_px: the topmost and bottommost points of the printed letter G itself, not of any surrounding logo, emblem or the rest of the word. The G is often partly on the cream head and partly on the dark stout; follow the letter's own outline across both.
- boundary_px: the line where the dark stout meets the cream head. This is the line between dark and light inside the glass, not the top of the head and not the rim. Seen from slightly above, this line curves, so measure it exactly where it crosses the G: at the G's horizontal middle. Without a G, measure it at the glass's vertical midline.
- glass_rim_px: the top rim of the glass, at its vertical midline.
- glass_base_px: the bottom of the liquid, where it meets the inside base of the glass, at its vertical midline.

Rules:
- Be precise to a few pixels: zoom in on the G and on the line before you answer.
- Return null for any line you cannot see clearly. A null is far better than a guess.
- is_live_photo_of_real_glass is false only when you see clear signs the camera photographed a picture instead of a real glass: a screenshot (status bar, app or website interface, overlaid text or buttons), a photo of a screen (visible pixels, moiré, screen glare, bezels or a device frame), or a photo of a printed photo or poster (paper edges, print texture). An ordinary photo of a real pint, even blurry, dark or at an angle, is true. Still measure everything else as usual.
- is_stout_pint is false for anything that isn't a glass of stout: another drink, an empty glass, a drawing.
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

/** Width and height from a JPEG's frame header (SOFn marker), or null when the bytes aren't a readable JPEG. */
export function jpegSize(bytes: Uint8Array): { width: number; height: number } | null {
  if (bytes.length < 4 || bytes[0] !== 0xff || bytes[1] !== 0xd8) return null;
  let i = 2;
  while (i + 9 < bytes.length) {
    if (bytes[i] !== 0xff) return null;
    const marker = bytes[i + 1];
    // Fill bytes and markers without a length.
    if (marker === 0xff) {
      i += 1;
      continue;
    }
    if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      i += 2;
      continue;
    }
    const length = (bytes[i + 2] << 8) | bytes[i + 3];
    // SOF0–SOF15, except DHT (C4), JPG (C8) and DAC (CC).
    if (marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc) {
      const height = (bytes[i + 5] << 8) | bytes[i + 6];
      const width = (bytes[i + 7] << 8) | bytes[i + 8];
      return width > 0 && height > 0 ? { width, height } : null;
    }
    i += 2 + length;
  }
  return null;
}

/** The model's pixel rows as the 0..1 fractions `Measurements` uses. Non-numbers pass through for parseMeasurements to reject. */
export function toFractions(raw: unknown, height: number): unknown {
  if (typeof raw !== "object" || raw === null) return raw;
  const v = raw as Record<string, unknown>;
  const fraction = (value: unknown) => (typeof value === "number" ? value / height : value);
  return {
    ...v,
    g_top_y: fraction(v.g_top_px),
    g_bottom_y: fraction(v.g_bottom_px),
    glass_rim_y: fraction(v.glass_rim_px),
    glass_base_y: fraction(v.glass_base_px),
    boundary_y: fraction(v.boundary_px),
  };
}

export async function measure(jpeg: Uint8Array): Promise<MeasureResult> {
  const size = jpegSize(jpeg);
  if (!size) {
    throw new MeasureError("invalid_output", "The photo isn't a readable JPEG");
  }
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
            { type: "image", source: { type: "base64", media_type: "image/jpeg", data: encodeBase64(jpeg) } },
            { type: "text", text: `Measure this photo. It is ${size.width} × ${size.height} pixels.` },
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

  const cost = responseCost(response.model, response.usage);
  if (response.stop_reason === "refusal") {
    throw new MeasureError("refusal", "The model declined to measure this photo", cost);
  }
  if (response.stop_reason === "max_tokens") {
    throw new MeasureError("truncated", "The measurement was cut off", cost);
  }

  const text = response.content.findLast((block) => block.type === "text");
  let parsed: unknown;
  try {
    parsed = text?.type === "text" ? JSON.parse(text.text) : undefined;
  } catch {
    parsed = undefined;
  }
  const measurements = parseMeasurements(toFractions(parsed, size.height));
  if (!measurements) {
    throw new MeasureError("invalid_output", "The model's answer didn't match the measurement schema", cost);
  }
  return { measurements, model: response.model, cost_usd: cost };
}
