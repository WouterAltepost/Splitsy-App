// One candidate, one research call: Claude searches the web and reports a verdict with report_verdict.
// A client tool with tool_choice auto (forced tool use isn't available on Claude Opus 5.5 or Sonnet 5.5).

import Anthropic from "@anthropic-ai/sdk";
import { MAX_WEB_SEARCHES, RESEARCH_EFFORT, RESEARCH_MAX_TOKENS, RESEARCH_MODEL, RESEARCH_TIMEOUT_MS, WEB_SEARCH_TOOL } from "./config.ts";
import { type Candidate, parseVerdict, REPORT_TOOL, RESEARCH_SYSTEM_PROMPT, researchPrompt, type ResearchResult } from "./import.ts";

export interface ResearchUsage {
  input_tokens: number;
  output_tokens: number;
  cache_read_input_tokens: number;
  web_search_requests: number;
}

export interface ResearchOutcome {
  result: ResearchResult;
  model: string;
  usage: ResearchUsage;
}

/** pause_turn continuations allowed when the server's search loop runs long. */
const MAX_CONTINUATIONS = 2;

let client: Anthropic | undefined;

export async function research(candidate: Candidate, area: { label: string; country: string }): Promise<ResearchOutcome> {
  // maxRetries 0: a failed candidate goes back to pending and is retried on a later run.
  client ??= new Anthropic({ timeout: RESEARCH_TIMEOUT_MS, maxRetries: 0 });

  const usage: ResearchUsage = { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, web_search_requests: 0 };
  const messages: Anthropic.Beta.Messages.BetaMessageParam[] = [
    { role: "user", content: researchPrompt(candidate, area.label) },
  ];

  // Claude Haiku 5.5 has no server-side refusal fallback; send the parameter only for models that do.
  const fallback = RESEARCH_MODEL.includes("haiku")
    ? {}
    : { betas: ["server-side-fallback-2026-07-01"] as Anthropic.Beta.AnthropicBeta[], fallbacks: "default" as const };

  for (let turn = 0; turn <= MAX_CONTINUATIONS; turn++) {
    const response = await client.beta.messages.create({
      model: RESEARCH_MODEL,
      max_tokens: RESEARCH_MAX_TOKENS,
      ...fallback,
      system: RESEARCH_SYSTEM_PROMPT,
      output_config: { effort: RESEARCH_EFFORT },
      tools: [
        {
          type: WEB_SEARCH_TOOL,
          name: "web_search",
          max_uses: MAX_WEB_SEARCHES,
          user_location: { type: "approximate", city: area.label, country: area.country },
        },
        REPORT_TOOL,
      ],
      tool_choice: { type: "auto" },
      messages,
    });

    usage.input_tokens += response.usage.input_tokens;
    usage.output_tokens += response.usage.output_tokens;
    usage.cache_read_input_tokens += response.usage.cache_read_input_tokens ?? 0;
    usage.web_search_requests += response.usage.server_tool_use?.web_search_requests ?? 0;

    if (response.stop_reason === "refusal") throw new Error("The model declined to research this bar");

    const report = response.content.find((block) => block.type === "tool_use" && block.name === REPORT_TOOL.name);
    if (report && report.type === "tool_use") {
      const result = parseVerdict(report.input);
      if (!result) throw new Error("report_verdict input didn't match the schema");
      return { result, model: response.model, usage };
    }

    if (response.stop_reason === "pause_turn") {
      // The server paused a long search loop: send the turn back so it can continue.
      messages.push({ role: "assistant", content: response.content });
      continue;
    }
    throw new Error(`No verdict reported (stop reason: ${response.stop_reason})`);
  }
  throw new Error("No verdict after the search loop paused too often");
}
