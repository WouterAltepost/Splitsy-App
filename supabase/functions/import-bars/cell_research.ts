// The paid research of one cell, step by step. Every I/O step is passed in (Deps), so the order —
// claim, reserve under the monthly cap, then call Claude — is unit-tested in import_test.ts.

import { MONTHLY_RESEARCH_CAP_USD, PAID_RESEARCH_ENABLED, RESEARCH_LIST_LIMIT, RESEARCH_RESERVE_USD } from "./config.ts";
import type { Cell } from "./import.ts";
import { matchReport, researchPrompt, type UnknownCandidate } from "./research.ts";
import type { CellResearchOutcome } from "./claude.ts";

export interface ResearchCell extends Cell {
  country: string | null;
  label: string | null;
}

export interface Deps {
  enabled?: boolean;
  capUsd?: number;
  claimCell(): Promise<ResearchCell | null>;
  /** Reserves amount under the monthly cap. Returns the month (for settling) or null when refused. */
  reserve(amountUsd: number, capUsd: number): Promise<string | null>;
  settle(month: string, reservedUsd: number, actualUsd: number): Promise<void>;
  unknownCandidates(cellId: string): Promise<UnknownCandidate[]>;
  research(prompt: string, location: { city: string | null; country: string | null }): Promise<CellResearchOutcome>;
  finishCandidate(ref: string, verdict: "yes" | "likely", evidenceUrl: string | null, note: string, model: string): Promise<void>;
  finishCell(cellId: string, outcome: "done" | "none" | "skipped" | "retry", note: string | null): Promise<void>;
}

export type ResearchRunResult =
  | { skipped: "disabled" | "no_work" | "budget_cap"; cell?: string }
  | { cell: string; outcome: "skipped"; reason: string }
  | { cell: string; outcome: "done"; found: number; matched: number; cost_usd: number }
  | { cell: string; outcome: "error"; error: string; cost_usd: number };

export async function runCellResearch(deps: Deps): Promise<ResearchRunResult> {
  if (!(deps.enabled ?? PAID_RESEARCH_ENABLED)) return { skipped: "disabled" };
  const cap = deps.capUsd ?? MONTHLY_RESEARCH_CAP_USD;

  const cell = await deps.claimCell();
  if (!cell) return { skipped: "no_work" };

  const candidates = await deps.unknownCandidates(cell.id);
  if (candidates.length === 0) {
    await deps.finishCell(cell.id, "skipped", "Nothing left to research.");
    return { cell: cell.id, outcome: "skipped", reason: "no_candidates" };
  }

  // The hard cap: no reservation, no call. The cell goes back in line for next month.
  const month = await deps.reserve(RESEARCH_RESERVE_USD, cap);
  if (!month) {
    await deps.finishCell(cell.id, "none", null);
    return { skipped: "budget_cap", cell: cell.id };
  }

  const label = cell.label ?? `the area around ${((cell.min_lat + cell.max_lat) / 2).toFixed(3)}, ${((cell.min_lng + cell.max_lng) / 2).toFixed(3)}`;
  const { text, listed } = researchPrompt(label, candidates, RESEARCH_LIST_LIMIT);
  const city = cell.label?.split(",")[0]?.trim() || null;

  let outcome: CellResearchOutcome;
  try {
    outcome = await deps.research(text, { city, country: cell.country });
  } catch (e) {
    const spent = Number((e as { cost_usd?: number })?.cost_usd ?? RESEARCH_RESERVE_USD);
    await deps.settle(month, RESEARCH_RESERVE_USD, spent);
    // The try counts: retried on a later run (at most 3 tries per cell), still under the cap.
    await deps.finishCell(cell.id, "retry", `Research failed: ${e instanceof Error ? e.message : String(e)}`.slice(0, 500));
    return { cell: cell.id, outcome: "error", error: e instanceof Error ? e.message : String(e), cost_usd: spent };
  }
  await deps.settle(month, RESEARCH_RESERVE_USD, outcome.cost_usd);

  const matches = matchReport(outcome.bars, listed, candidates);
  for (const match of matches) {
    await deps.finishCandidate(match.osm_ref, match.verdict, match.evidence_url, match.note, outcome.model);
  }
  await deps.finishCell(cell.id, "done", `${outcome.bars.length} bars reported, ${matches.length} matched; $${outcome.cost_usd.toFixed(4)}.`);
  return { cell: cell.id, outcome: "done", found: outcome.bars.length, matched: matches.length, cost_usd: Number(outcome.cost_usd.toFixed(4)) };
}
