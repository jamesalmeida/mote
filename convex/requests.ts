import { HOUR, RateLimiter } from "@convex-dev/rate-limiter";
import { v } from "convex/values";
import { components, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalAction, internalMutation, type ActionCtx } from "./_generated/server";

/**
 * Passing on what Mote couldn't do. When a person asks for something outside
 * what Mote can build or do, the model says so and calls `request_feature`;
 * that opens an issue in the app's repository, so the gap is written down
 * where the work gets planned instead of being lost in a conversation.
 *
 * The same request again (from anyone) adds a note to the issue already open
 * rather than opening another: `requests` remembers which issue a title led to.
 *
 * Where issues go is configuration, not code: `REQUESTS_REPO` (`owner/name`)
 * and `REQUESTS_GITHUB_TOKEN` (a token that may write issues there and
 * nothing else) in the deployment's environment. Without both, the model is
 * not given the tool at all.
 *
 * The words come from the model, prompted by a stranger on a public endpoint,
 * so they are cut to length, stripped of mentions, and rate limited.
 */

const limiter = new RateLimiter(components.rateLimiter, {
  requestsPerInstall: { kind: "token bucket", rate: 100, period: 24 * HOUR, capacity: 100 },
  requestsGlobal: { kind: "fixed window", rate: 300, period: 24 * HOUR },
});

export const MAX_TITLE_CHARS = 100;
const MAX_DETAIL_CHARS = 1_200;
const LABEL = "from-mote";
const GITHUB_TIMEOUT_MS = 10_000;

type Destination = { repo: string; token: string };

function destination(): Destination | null {
  const repo = process.env.REQUESTS_REPO?.trim();
  const token = process.env.REQUESTS_GITHUB_TOKEN?.trim();
  return repo && /^[\w.-]+\/[\w.-]+$/.test(repo) && token ? { repo, token } : null;
}

/** Whether there is somewhere to send requests. */
export const canFile = (): boolean => destination() !== null;

/**
 * Text fit to go in an issue: no control characters, nobody mentioned (an
 * `@name` in an issue sends that person a notification), cut to `max`. Pure.
 */
export function tidy(text: string, max: number, oneLine = false): string {
  const clean = text
    .replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, " ")
    .replace(/@(?=[\w-])/g, "@​")
    .replace(oneLine ? /\s+/g : /[^\S\n]+/g, " ")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  return clean.length > max ? `${clean.slice(0, max - 1).trimEnd()}…` : clean;
}

/** Words that say nothing about which ability is meant. */
const FILLER = new Set(
  "a an the to for of in on at my me i it can could add show see view let lets way able ability support with and or that so from".split(" "),
);

/**
 * A title boiled down to the words that matter, in a fixed order, so
 * "Export the chat history" and "Chat history export" count as one request. Pure.
 */
export function slugOf(title: string): string {
  const words = title.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];
  return [...new Set(words.filter((word) => !FILLER.has(word)))].sort().join("-").slice(0, 120);
}

/** The issue as it will read. Pure. */
export function issueBody(wanted: string, missing: string): string {
  const parts = [`**What they wanted**\n\n${wanted}`];
  if (missing) parts.push(`**What Mote couldn't do**\n\n${missing}`);
  parts.push("_Filed by Mote from a conversation, in its own words. Nothing here was written by the person._");
  return parts.join("\n\n");
}

type Claim = { ok: true; issue: number | null } | { ok: false; error: string };

/** Takes one from the limits and says whether this request already has an issue. */
export const claim = internalMutation({
  args: { installId: v.id("installs"), slug: v.string() },
  handler: async (ctx, { installId, slug }): Promise<Claim> => {
    const mine = await limiter.limit(ctx, "requestsPerInstall", { key: installId });
    const everyone = mine.ok ? await limiter.limit(ctx, "requestsGlobal") : mine;
    if (!mine.ok || !everyone.ok) {
      return { ok: false, error: "Enough requests have been passed on for today. Tell them you can't do it yet; don't say it was passed on." };
    }
    const known = await ctx.db
      .query("requests")
      .withIndex("by_slug", (q) => q.eq("slug", slug))
      .first();
    return { ok: true, issue: known?.issue ?? null };
  },
});

/** Notes which issue a request led to, or that it was asked for again. */
export const record = internalMutation({
  args: { slug: v.string(), title: v.string(), issue: v.number() },
  handler: async (ctx, { slug, title, issue }): Promise<null> => {
    const known = await ctx.db
      .query("requests")
      .withIndex("by_slug", (q) => q.eq("slug", slug))
      .first();
    if (known) await ctx.db.patch("requests", known._id, { issue, asks: known.asks + 1 });
    else await ctx.db.insert("requests", { slug, title, issue, asks: 1 });
    return null;
  },
});

type Posted = { ok: true; number: number } | { ok: false; status: number };

async function post(to: Destination, path: string, body: unknown): Promise<Posted> {
  try {
    const response = await fetch(`https://api.github.com/repos/${to.repo}${path}`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${to.token}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "Content-Type": "application/json",
        "User-Agent": "mote-server",
      },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(GITHUB_TIMEOUT_MS),
    });
    if (!response.ok) return { ok: false, status: response.status };
    const made = (await response.json()) as { number?: unknown };
    return { ok: true, number: typeof made.number === "number" ? made.number : 0 };
  } catch {
    return { ok: false, status: 0 };
  }
}

/** `filedAs` is said plainly so the model never claims it isn't an issue. */
export type Filed = { ok: true; passedOn: true; filedAs: string; askedBefore: boolean } | { ok: false; error: string };

const FILED_AS = "an issue in Mote's own GitHub repository, where the people who build Mote track what to make next";

/**
 * Open an issue for something Mote couldn't do, or add to the one already
 * open for it. Never throws: the answer goes back to the model either way.
 */
export async function fileRequest(
  ctx: ActionCtx,
  installId: Id<"installs">,
  input: { title: string; wanted: string; missing?: string },
): Promise<Filed> {
  const failed: Filed = { ok: false, error: "It couldn't be passed on just now. Tell them you can't do it yet; don't say it was passed on." };
  const to = destination();
  if (!to) return failed;
  const title = tidy(input.title, MAX_TITLE_CHARS, true);
  const wanted = tidy(input.wanted, MAX_DETAIL_CHARS);
  const slug = slugOf(title);
  if (!slug || !wanted) return { ok: false, error: "Give a short title naming the missing ability, and say what they wanted." };

  const claimed: Claim = await ctx.runMutation(internal.requests.claim, { installId, slug });
  if (!claimed.ok) return claimed;

  if (claimed.issue !== null) {
    const noted = await post(to, `/issues/${claimed.issue}/comments`, { body: `Asked for again.\n\n${wanted}` });
    if (noted.ok) {
      await ctx.runMutation(internal.requests.record, { slug, title, issue: claimed.issue });
      return { ok: true, passedOn: true, filedAs: FILED_AS, askedBefore: true };
    }
    // The issue has gone (deleted, or moved to another repository): start a new one.
    if (noted.status !== 404 && noted.status !== 410) {
      console.warn(`request not added to issue: ${noted.status}`);
      return failed;
    }
  }

  const opened = await post(to, "/issues", {
    title,
    body: issueBody(wanted, tidy(input.missing ?? "", MAX_DETAIL_CHARS)),
    labels: [LABEL],
  });
  if (!opened.ok || !opened.number) {
    console.warn(`request not filed: ${opened.ok ? "no issue number" : opened.status}`);
    return failed;
  }
  await ctx.runMutation(internal.requests.record, { slug, title, issue: opened.number });
  return { ok: true, passedOn: true, filedAs: FILED_AS, askedBefore: false };
}

/** The same thing as a function to run by hand or from a test. */
export const file = internalAction({
  args: { installId: v.id("installs"), title: v.string(), wanted: v.string(), missing: v.optional(v.string()) },
  handler: async (ctx, { installId, ...input }): Promise<Filed> => fileRequest(ctx, installId, input),
});
