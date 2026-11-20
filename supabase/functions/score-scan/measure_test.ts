import { assertAlmostEquals, assertEquals } from "@std/assert";
import { jpegSize, MEASUREMENT_SCHEMA, toFractions } from "./measure.ts";
import { parseMeasurements } from "./score.ts";

/** SOI, an APP0 segment, then a baseline frame header for `width` × `height`. */
function fakeJpeg(width: number, height: number, frameMarker = 0xc0): Uint8Array {
  const app0 = [0xff, 0xe0, 0x00, 0x10, ...new Array(14).fill(0)];
  const sof = [0xff, frameMarker, 0x00, 0x11, 0x08, height >> 8, height & 0xff, width >> 8, width & 0xff, 0x03, ...new Array(9).fill(0)];
  return new Uint8Array([0xff, 0xd8, ...app0, ...sof, 0xff, 0xd9]);
}

Deno.test("jpegSize reads baseline and progressive frame headers", () => {
  assertEquals(jpegSize(fakeJpeg(1932, 2576)), { width: 1932, height: 2576 });
  assertEquals(jpegSize(fakeJpeg(387, 516, 0xc2)), { width: 387, height: 516 });
});

Deno.test("jpegSize rejects bytes that aren't a JPEG", () => {
  assertEquals(jpegSize(new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0, 0, 0, 0, 0, 0, 0])), null);
  assertEquals(jpegSize(new Uint8Array([0xff, 0xd8])), null);
});

Deno.test("pixel rows become 0..1 fractions that parse as measurements", () => {
  const raw = {
    is_live_photo_of_real_glass: true, is_stout_pint: true, glass_fully_visible: true, g_logo_visible: true,
    g_top_px: 1000, g_bottom_px: 1200, glass_rim_px: 400, glass_base_px: 2200, boundary_px: 1100,
    confidence: 0.9, issues: [],
  };
  const m = parseMeasurements(toFractions(raw, 2000))!;
  assertEquals([m.g_top_y, m.g_bottom_y, m.glass_rim_y, m.glass_base_y, m.boundary_y], [0.5, 0.6, 0.2, 1.1, 0.55]);
});

Deno.test("missing rows stay null", () => {
  const raw = {
    is_live_photo_of_real_glass: true, is_stout_pint: true, glass_fully_visible: false, g_logo_visible: false,
    g_top_px: null, g_bottom_px: null, glass_rim_px: null, glass_base_px: null, boundary_px: 900,
    confidence: 0.7, issues: ["glass_cut_off"],
  };
  const m = parseMeasurements(toFractions(raw, 1800))!;
  assertEquals([m.g_top_y, m.boundary_y], [null, 0.5]);
});

Deno.test("a scan's cost comes from its usage, unknown models on the high side", async () => {
  const { responseCost } = await import("./measure.ts");
  // 5,000 input and 2,000 output tokens on Sonnet 5.5: $0.01 + $0.02.
  assertAlmostEquals(responseCost("claude-sonnet-5-5", { input_tokens: 5_000, output_tokens: 2_000 }), 0.03, 1e-9);
  assertAlmostEquals(responseCost("some-fallback", { input_tokens: 1_000_000, output_tokens: 0 }), 5, 1e-9);
});

Deno.test("the schema asks whether it's a live photo of a real glass, and requires it", () => {
  assertEquals(MEASUREMENT_SCHEMA.properties.is_live_photo_of_real_glass.type, "boolean");
  assertEquals((MEASUREMENT_SCHEMA.required as readonly string[]).includes("is_live_photo_of_real_glass"), true);
});
