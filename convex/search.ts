import { createAnthropic } from "@ai-sdk/anthropic";
import { generateText } from "ai";

/**
 * Web search as one ordinary tool, the same for every model Mote can run on.
 *
 * Each provider has its own built-in search, but their records of a search
 * are not interchangeable: a conversation that searched on one model could no
 * longer continue on another. So the search runs here, as a separate small
 * request, and only its plain-text answer enters the conversation.
 */
const SEARCH_MODEL = "claude-haiku-5-5";
const MAX_SEARCHES = 2;
const SEARCH_TIMEOUT_MS = 25_000;
export const MAX_QUERY_CHARS = 400;
const MAX_ANSWER_CHARS = 2_000;

const BRIEF = `You look things up for a voice assistant. Search the web for the question, then reply with just the facts it needs, in plain text: a few short sentences with the specific numbers, names, dates and times. Say how current the information is when that matters. No markdown, no links, no preamble. If the search doesn't answer the question, say what you couldn't find.`;

export type SearchOutcome = { ok: true; answer: string } | { ok: false; error: string };

/** The question to search for, or why it can't be searched. */
export function searchQuery(raw: string): { ok: true; query: string } | { ok: false; error: string } {
  const query = raw.trim().replace(/\s+/g, " ");
  if (!query) return { ok: false, error: "Nothing to search for." };
  if (query.length > MAX_QUERY_CHARS) return { ok: false, error: "That search is too long; ask for one thing." };
  return { ok: true, query };
}

/** Explains rather than throws, so the model can tell the person the search didn't work. */
export async function searchWeb(raw: string): Promise<SearchOutcome> {
  const checked = searchQuery(raw);
  if (!checked.ok) return checked;

  const key = process.env.ANTHROPIC_API_KEY;
  if (!key) return { ok: false, error: "Web search isn't set up on this server." };
  const anthropic = createAnthropic({ apiKey: key });

  try {
    const result = await generateText({
      model: anthropic(SEARCH_MODEL),
      system: BRIEF,
      prompt: checked.query,
      tools: { web_search: anthropic.tools.webSearch_20250305({ maxUses: MAX_SEARCHES }) },
      abortSignal: AbortSignal.timeout(SEARCH_TIMEOUT_MS),
      maxRetries: 1,
    });
    const answer = result.text.trim().slice(0, MAX_ANSWER_CHARS);
    if (!answer) return { ok: false, error: "The search came back empty." };
    return { ok: true, answer };
  } catch (error) {
    console.error("web search failed", error);
    return { ok: false, error: "The web search didn't work just now." };
  }
}
