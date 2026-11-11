// Pure logic for the paid research of one cell: the prompt, the report tool, parsing the report and
// matching the bars it names to the cell's candidates. No I/O, so it's unit-tested in import_test.ts.
// The brand name appears only here (research prompts) and in stored evidence, never in the app.

import { MODEL_PRICES, WEB_SEARCH_PRICE_USD } from "./config.ts";

/** A cell candidate without a verdict yet, as listed in the prompt. */
export interface UnknownCandidate {
  osm_ref: string;
  name: string;
  address: string | null;
  tags: Record<string, string>;
}

export interface ReportedBar {
  number: number | null;
  name: string;
  verdict: "yes" | "likely";
  evidence_url: string | null;
  note: string;
}

export interface Match {
  osm_ref: string;
  verdict: "yes" | "likely";
  evidence_url: string | null;
  note: string;
}

/** The client tool the model calls once, at the end, with the bars it found evidence for. */
export const REPORT_TOOL = {
  name: "report_bars",
  description: "Report the bars in this area that serve Guinness on draught. Call this exactly once, after researching.",
  strict: true,
  input_schema: {
    type: "object" as const,
    properties: {
      bars: {
        type: "array",
        description: "Every bar you found evidence for. Leave out bars without evidence. May be empty.",
        items: {
          type: "object",
          properties: {
            number: {
              anyOf: [{ type: "integer" }, { type: "null" }],
              description: "The bar's number in the list, or null when it isn't on the list",
            },
            name: { type: "string", description: "The bar's name as your source writes it" },
            verdict: {
              type: "string",
              enum: ["yes", "likely"],
              description: "yes: a source shows Guinness on draught here. likely: an Irish pub or strong indirect evidence.",
            },
            evidence_url: {
              anyOf: [{ type: "string" }, { type: "null" }],
              description: "The page that best supports the verdict, or null",
            },
            note: { type: "string", description: "One short sentence on what the evidence says" },
          },
          required: ["number", "name", "verdict", "evidence_url", "note"],
          additionalProperties: false,
        },
      },
    },
    required: ["bars"],
    additionalProperties: false,
  },
};

export const RESEARCH_SYSTEM_PROMPT = `You research one neighbourhood for a map of bars that pour Guinness on draught.

You get the area's name and a numbered list of its pubs and bars from OpenStreetMap. Use web search to find which of them pour Guinness on draught: articles and guides about the best pint of Guinness in the area, Irish pubs, tap lists, the bars' own menus, review sites. Bottles or cans don't count; draught does.

You have at most two web searches. Search for the area, not for single bars: for example "best Guinness <area>" or "Irish pub <area>". Then call report_bars exactly once with every bar you found evidence for:
- yes: a source shows Guinness on draught at this bar.
- likely: an Irish pub, or strong indirect evidence (reviews mentioning a pint of Guinness there).
Give the bar's list number when it's on the list. A bar in this area that isn't on the list may be reported with number null and its name. Leave out anything without evidence, and anything outside this area. Be careful with bars that share a name with a bar elsewhere.`;

/** The prompt for one cell. Returns the text and the candidates in list order (number = index + 1). */
export function researchPrompt(label: string, candidates: UnknownCandidate[], limit: number): { text: string; listed: UnknownCandidate[] } {
  const listed = [...candidates]
    .sort((a, b) => Number(b.tags.amenity === "pub") - Number(a.tags.amenity === "pub") || a.name.localeCompare(b.name))
    .slice(0, limit);
  const lines = [`Area: ${label}`, "", "Pubs and bars in this area (OpenStreetMap):"];
  listed.forEach((c, i) => {
    const street = c.address ?? c.tags["addr:street"] ?? "";
    lines.push(`${i + 1}. ${c.name}${street ? `, ${street}` : ""}${c.tags.amenity ? ` (${c.tags.amenity})` : ""}`);
  });
  lines.push("", "Which of these pour Guinness on draught? Research, then call report_bars.");
  return { text: lines.join("\n"), listed };
}

/** Checks the model's report_bars input. Returns null when it doesn't fit the schema. */
export function parseReport(input: unknown): ReportedBar[] | null {
  const bars = (input as { bars?: unknown })?.bars;
  if (!Array.isArray(bars)) return null;
  const result: ReportedBar[] = [];
  for (const raw of bars) {
    const b = raw as Record<string, unknown>;
    if (typeof b?.name !== "string" || (b.verdict !== "yes" && b.verdict !== "likely")) continue;
    const number = typeof b.number === "number" && Number.isInteger(b.number) ? b.number : null;
    const url = typeof b.evidence_url === "string" && /^https?:\/\//i.test(b.evidence_url) ? b.evidence_url.slice(0, 500) : null;
    const note = typeof b.note === "string" ? b.note.slice(0, 500) : "";
    result.push({ number, name: b.name.slice(0, 120), verdict: b.verdict, evidence_url: url, note });
  }
  return result;
}

const FILLER = new Set(["the", "pub", "bar", "irish", "cafe", "café", "tavern", "and", "de", "het", "le", "la", "el", "das", "der"]);

/** A comparable form of a bar name: lower case, no accents, punctuation or filler words. */
export function normalizeName(name: string): string {
  return name
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/['’`]/g, "")
    .replace(/&/g, " and ")
    .split(/[^a-z0-9]+/)
    .filter((word) => word && !FILLER.has(word))
    .join(" ");
}

function sameBar(a: string, b: string): boolean {
  const x = normalizeName(a);
  const y = normalizeName(b);
  if (!x || !y) return false;
  if (x === y) return true;
  // "Oreillys" vs "Oreillys Dublin": one name contains the other, and the shorter is distinctive enough.
  const [short, long] = x.length <= y.length ? [x, y] : [y, x];
  return short.length >= 5 && ` ${long} `.includes(` ${short} `);
}

/**
 * Matches reported bars to candidates: by list number when the name agrees, otherwise by name among
 * all the cell's unknown candidates (only when exactly one fits). Unmatched bars are dropped.
 */
export function matchReport(report: ReportedBar[], listed: UnknownCandidate[], all: UnknownCandidate[]): Match[] {
  const matches = new Map<string, Match>();
  for (const bar of report) {
    let target: UnknownCandidate | undefined;
    const numbered = bar.number !== null ? listed[bar.number - 1] : undefined;
    if (numbered && sameBar(numbered.name, bar.name)) {
      target = numbered;
    } else {
      const fits = all.filter((c) => sameBar(c.name, bar.name));
      if (fits.length === 1) target = fits[0];
    }
    if (!target) continue;
    const known = matches.get(target.osm_ref);
    if (known && known.verdict === "yes") continue;
    matches.set(target.osm_ref, { osm_ref: target.osm_ref, verdict: bar.verdict, evidence_url: bar.evidence_url, note: bar.note });
  }
  return [...matches.values()];
}

/** The price list entry for a model id (also for dated ids). Unknown models are priced like Opus, to stay safe. */
function priceFor(model: string) {
  const key = Object.keys(MODEL_PRICES).find((k) => model === k || model.startsWith(`${k}-`));
  return MODEL_PRICES[key ?? "claude-opus-5-5"];
}

/** List-price cost of one API request, in US dollars, including its web searches. */
export function requestCost(
  model: string,
  usage: { input_tokens: number; output_tokens: number; cache_read_input_tokens?: number; web_search_requests: number },
): number {
  const price = priceFor(model);
  const prompt = usage.input_tokens + (usage.cache_read_input_tokens ?? 0);
  const long = price.longFrom !== undefined && prompt > price.longFrom;
  const input = long ? price.longInput! : price.input;
  const output = long ? price.longOutput! : price.output;
  return (prompt * input + usage.output_tokens * output) / 1e6 + usage.web_search_requests * WEB_SEARCH_PRICE_USD;
}
