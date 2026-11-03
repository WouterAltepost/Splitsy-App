// Compares two versions of the score-scan measurement on hand-marked photos, with a hard dollar cap.
//
//   deno run -A --config supabase/functions/score-scan/deno.json --env-file=supabase/.env.local \
//     supabase/scripts/scan_eval.ts [repeats] [capDollars]
//
// Reads build/scan-eval/truth.json and build/scan-eval/photos/<id>.jpg (not committed: they're real scans).
// "baseline" is build/scan-eval/baseline/measure.ts (the previous version, base64 in); "current" is the
// function's measure.ts (bytes in). Error is in G heights, the unit the score uses.
import { measure as currentMeasure } from "../functions/score-scan/measure.ts";
import { computeOffset, type Measurements, scoreFor, validate } from "../functions/score-scan/score.ts";
import { encodeBase64 } from "@std/encoding/base64";

type Measure = (jpeg: Uint8Array) => Promise<{ measurements: Measurements }>;

const root = new URL("../../build/scan-eval/", import.meta.url);
const { measure: baselineMeasure } = await import(new URL("baseline/measure.ts", root).href);
const truth: Record<string, { g_top: number; g_bottom: number; line: number } | string> = JSON.parse(
  await Deno.readTextFile(new URL("truth.json", root)),
);
const repeats = Number(Deno.args[0] ?? 2);
const capDollars = Number(Deno.args[1] ?? 1.8);

// Sonnet 5.5: $2 / MTok in, $10 / MTok out. Counted from every API response, so the cap is real.
let spent = 0;
const realFetch = globalThis.fetch;
globalThis.fetch = async (input, init) => {
  if (spent >= capDollars) throw new Error(`cost cap of $${capDollars} reached`);
  const response = await realFetch(input, init);
  const url = input instanceof Request ? input.url : String(input);
  if (url.includes("api.anthropic.com")) {
    try {
      const usage = (await response.clone().json()).usage;
      if (usage) spent += ((usage.input_tokens ?? 0) * 2 + (usage.output_tokens ?? 0) * 10) / 1e6;
    } catch {
      // Not JSON: nothing to count.
    }
  }
  return response;
};

const variants: Record<string, Measure> = {
  baseline: (jpeg) => baselineMeasure(encodeBase64(jpeg)),
  current: (jpeg) => currentMeasure(jpeg),
};

const errors: Record<string, number[]> = { baseline: [], current: [] };
for (const [id, t] of Object.entries(truth)) {
  if (typeof t === "string") continue;
  const jpeg = await Deno.readFile(new URL(`photos/${id}.jpg`, root));
  const gH = t.g_bottom - t.g_top;
  const trueR = (t.line - (t.g_top + gH / 2)) / gH;
  for (const [name, run] of Object.entries(variants)) {
    for (let i = 0; i < repeats; i++) {
      let row: string;
      try {
        const { measurements: m } = await run(jpeg);
        const v = validate(m);
        if (v.ok) {
          const { r } = computeOffset(m, v.mode);
          errors[name].push(Math.abs(r - trueR));
          row = `${id} ${name}: r ${r.toFixed(2)} vs true ${trueR.toFixed(2)} | score ${scoreFor(r)} vs ${scoreFor(trueR)} | ` +
            `G ${m.g_top_y?.toFixed(3)}–${m.g_bottom_y?.toFixed(3)} line ${m.boundary_y?.toFixed(3)}`;
        } else {
          row = `${id} ${name}: rejected (${v.reason})`;
        }
      } catch (e) {
        row = `${id} ${name}: error ${e instanceof Error ? e.message : e}`;
      }
      console.log(row, `($${spent.toFixed(3)} so far)`);
    }
  }
}

const mean = (xs: number[]) => xs.reduce((a, b) => a + b, 0) / Math.max(1, xs.length);
for (const [name, xs] of Object.entries(errors)) {
  console.log(`${name}: mean |error| ${mean(xs).toFixed(3)} G heights, worst ${Math.max(0, ...xs).toFixed(3)}, n=${xs.length}`);
}
console.log(`Spent about $${spent.toFixed(2)}`);
