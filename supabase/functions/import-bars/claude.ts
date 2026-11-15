// Claude with web search, then one report through a client tool (tool_choice auto, next to the basic
// server-side web search). Used for a cell's research (report_bars) and for a reported bar (report_check).

import Anthropic from "@anthropic-ai/sdk";
import {
  MAX_WEB_SEARCHES,
  REPORT_CHECK_MAX_SEARCHES,
  REPORT_CHECK_MAX_TOKENS,
  RESEARCH_EFFORT,
  RESEARCH_MAX_TOKENS,
  RESEARCH_MODEL,
  RESEARCH_TIMEOUT_MS,
  WEB_SEARCH_TOOL,
} from "./config.ts";
import { parseReport, REPORT_TOOL, type ReportedBar, requestCost, RESEARCH_SYSTEM_PROMPT } from "./research.ts";
import { type BarCheck, CHECK_SYSTEM_PROMPT, CHECK_TOOL, parseCheck } from "./report_check.ts";

export interface CellResearchOutcome {
  bars: ReportedBar[];
  model: string;
  /** List-price cost of every request this research made, in US dollars. */
  cost_usd: number;
  web_search_requests: number;
}

/** A failed research call, with the cost already spent (so it can still be settled). */
export class ResearchError extends Error {
  constructor(message: string, readonly cost_usd: number) {
    super(message);
  }
}

/** pause_turn continuations allowed when the server's search loop runs long. */
const MAX_CONTINUATIONS = 2;

let client: Anthropic | undefined;

interface SearchCall {
  system: string;
  prompt: string;
  tool: { name: string };
  maxSearches: number;
  maxTokens: number;
  location: { city: string | null; country: string | null };
}

/** Runs the search loop until the model calls the report tool. Returns the tool's input, the model and the cost. */
async function searchThenReport(call: SearchCall): Promise<{ input: unknown; model: string; cost_usd: number; web_search_requests: number }> {
  // maxRetries 0: a failed call is given back and retried on a later run, under the same monthly cap.
  client ??= new Anthropic({ timeout: RESEARCH_TIMEOUT_MS, maxRetries: 0 });

  let cost = 0;
  let searches = 0;
  const messages: Anthropic.Beta.Messages.BetaMessageParam[] = [{ role: "user", content: call.prompt }];
  const userLocation = call.location.country
    ? { type: "approximate" as const, country: call.location.country, ...(call.location.city ? { city: call.location.city } : {}) }
    : undefined;

  for (let turn = 0; turn <= MAX_CONTINUATIONS; turn++) {
    let response: Anthropic.Beta.Messages.BetaMessage;
    try {
      // Claude Haiku 5.5 has no server-side refusal fallback, so no fallbacks parameter.
      response = await client.beta.messages.create({
        model: RESEARCH_MODEL,
        max_tokens: call.maxTokens,
        system: call.system,
        output_config: { effort: RESEARCH_EFFORT },
        tools: [
          {
            type: WEB_SEARCH_TOOL,
            name: "web_search",
            max_uses: call.maxSearches,
            ...(userLocation ? { user_location: userLocation } : {}),
          },
          call.tool as Anthropic.Beta.Messages.BetaTool,
        ],
        tool_choice: { type: "auto" },
        messages,
      });
    } catch (e) {
      throw new ResearchError(e instanceof Error ? e.message : String(e), cost);
    }

    const used = {
      input_tokens: response.usage.input_tokens,
      output_tokens: response.usage.output_tokens,
      cache_read_input_tokens: response.usage.cache_read_input_tokens ?? 0,
      web_search_requests: response.usage.server_tool_use?.web_search_requests ?? 0,
    };
    cost += requestCost(response.model, used);
    searches += used.web_search_requests;

    if (response.stop_reason === "refusal") throw new ResearchError("The model declined", cost);

    const report = response.content.find((block) => block.type === "tool_use" && block.name === call.tool.name);
    if (report && report.type === "tool_use") {
      return { input: report.input, model: response.model, cost_usd: cost, web_search_requests: searches };
    }

    if (response.stop_reason === "pause_turn") {
      // The server paused a long search loop: send the turn back so it can continue.
      messages.push({ role: "assistant", content: response.content });
      continue;
    }
    throw new ResearchError(`No ${call.tool.name} (stop reason: ${response.stop_reason})`, cost);
  }
  throw new ResearchError("No report after the search loop paused too often", cost);
}

export async function researchCell(prompt: string, location: { city: string | null; country: string | null }): Promise<CellResearchOutcome> {
  const result = await searchThenReport({
    system: RESEARCH_SYSTEM_PROMPT,
    prompt,
    tool: REPORT_TOOL,
    maxSearches: MAX_WEB_SEARCHES,
    maxTokens: RESEARCH_MAX_TOKENS,
    location,
  });
  const bars = parseReport(result.input);
  if (!bars) throw new ResearchError("report_bars input didn't match the schema", result.cost_usd);
  return { bars, model: result.model, cost_usd: result.cost_usd, web_search_requests: result.web_search_requests };
}

export interface BarCheckOutcome {
  check: BarCheck;
  model: string;
  cost_usd: number;
}

/** One reported bar, one check: does it pour stout on draught? */
export async function checkReportedBar(prompt: string, location: { city: string | null; country: string | null }): Promise<BarCheckOutcome> {
  const result = await searchThenReport({
    system: CHECK_SYSTEM_PROMPT,
    prompt,
    tool: CHECK_TOOL,
    maxSearches: REPORT_CHECK_MAX_SEARCHES,
    maxTokens: REPORT_CHECK_MAX_TOKENS,
    location,
  });
  const check = parseCheck(result.input);
  if (!check) throw new ResearchError("report_check input didn't match the schema", result.cost_usd);
  return { check, model: result.model, cost_usd: result.cost_usd };
}
