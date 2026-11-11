// One cell, one research call: Claude searches the web for the area and reports the bars with
// report_bars. A client tool with tool_choice auto, next to the basic server-side web search.

import Anthropic from "@anthropic-ai/sdk";
import { MAX_WEB_SEARCHES, RESEARCH_EFFORT, RESEARCH_MAX_TOKENS, RESEARCH_MODEL, RESEARCH_TIMEOUT_MS, WEB_SEARCH_TOOL } from "./config.ts";
import { parseReport, REPORT_TOOL, type ReportedBar, requestCost, RESEARCH_SYSTEM_PROMPT } from "./research.ts";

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

export async function researchCell(prompt: string, location: { city: string | null; country: string | null }): Promise<CellResearchOutcome> {
  // maxRetries 0: a failed cell is given back and retried on a later run, under the same monthly cap.
  client ??= new Anthropic({ timeout: RESEARCH_TIMEOUT_MS, maxRetries: 0 });

  let cost = 0;
  let searches = 0;
  const messages: Anthropic.Beta.Messages.BetaMessageParam[] = [{ role: "user", content: prompt }];
  const userLocation = location.country
    ? { type: "approximate" as const, country: location.country, ...(location.city ? { city: location.city } : {}) }
    : undefined;

  for (let turn = 0; turn <= MAX_CONTINUATIONS; turn++) {
    let response: Anthropic.Beta.Messages.BetaMessage;
    try {
      // Claude Haiku 5.5 has no server-side refusal fallback, so no fallbacks parameter.
      response = await client.beta.messages.create({
        model: RESEARCH_MODEL,
        max_tokens: RESEARCH_MAX_TOKENS,
        system: RESEARCH_SYSTEM_PROMPT,
        output_config: { effort: RESEARCH_EFFORT },
        tools: [
          {
            type: WEB_SEARCH_TOOL,
            name: "web_search",
            max_uses: MAX_WEB_SEARCHES,
            ...(userLocation ? { user_location: userLocation } : {}),
          },
          REPORT_TOOL,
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

    if (response.stop_reason === "refusal") throw new ResearchError("The model declined to research this area", cost);

    const report = response.content.find((block) => block.type === "tool_use" && block.name === REPORT_TOOL.name);
    if (report && report.type === "tool_use") {
      const bars = parseReport(report.input);
      if (!bars) throw new ResearchError("report_bars input didn't match the schema", cost);
      return { bars, model: response.model, cost_usd: cost, web_search_requests: searches };
    }

    if (response.stop_reason === "pause_turn") {
      // The server paused a long search loop: send the turn back so it can continue.
      messages.push({ role: "assistant", content: response.content });
      continue;
    }
    throw new ResearchError(`No report (stop reason: ${response.stop_reason})`, cost);
  }
  throw new ResearchError("No report after the search loop paused too often", cost);
}
