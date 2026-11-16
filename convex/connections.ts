import { createMCPClient } from "@ai-sdk/mcp";
import { HOUR, RateLimiter } from "@convex-dev/rate-limiter";
import { ConvexError, v } from "convex/values";
import { components, internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { action, internalMutation, internalQuery, mutation, query } from "./_generated/server";
import {
  cacheableTools,
  checkUrl,
  MAX_CONNECTIONS,
  resultText,
  slugFor,
  type CachedTool,
} from "./connectionRules";
import { findInstall, hashToken, ownerOf } from "./identity";

/**
 * Outside services, reached over MCP (streamable HTTP).
 *
 * Connections are added by touch, in Safe Mode, never through the model: a
 * token is a secret and must not pass through a conversation. Once added, a
 * connection's tools join the model's tools for that install.
 */

/**
 * `add` is public and makes the server call an address the caller chose, so
 * it is rationed: per install, and across the whole deployment.
 */
const limiter = new RateLimiter(components.rateLimiter, {
  connectPerInstall: { kind: "fixed window", rate: 10, period: HOUR },
  connectGlobal: { kind: "fixed window", rate: 60, period: HOUR },
});

const CONNECT_TIMEOUT_MS = 15_000;
const CALL_TIMEOUT_MS = 30_000;

type Target = { url: string; authorization?: string };

async function withClient<T>(target: Target, timeoutMs: number, work: (client: Awaited<ReturnType<typeof createMCPClient>>) => Promise<T>): Promise<T> {
  const client = await createMCPClient({
    transport: {
      type: "http",
      url: target.url,
      headers: target.authorization ? { Authorization: target.authorization } : undefined,
    },
  });
  try {
    return await Promise.race([
      work(client),
      new Promise<never>((_, reject) => setTimeout(() => reject(new Error("The service took too long to answer.")), timeoutMs)),
    ]);
  } finally {
    await client.close().catch(() => {});
  }
}

/** Call one tool on a connected service. Returns text for the model; never throws. */
export async function callConnectionTool(
  target: Target,
  tool: string,
  args: Record<string, unknown>,
): Promise<{ ok: boolean; text: string }> {
  try {
    return await withClient(target, CALL_TIMEOUT_MS, async (client) =>
      resultText(await client.callTool({ name: tool, arguments: args })),
    );
  } catch (error) {
    return { ok: false, text: `The service couldn't be reached: ${error instanceof Error ? error.message : "unknown error"}` };
  }
}

/** What the app may know about a connection. No secret, no schemas. */
function summary(connection: Doc<"connections">) {
  return {
    name: connection.name,
    label: connection.label,
    host: new URL(connection.url).host,
    hasToken: connection.authorization !== undefined,
    tools: connection.tools.map((tool) => tool.name),
  };
}

/** The person's connections, as a JSON string (see `canvas.get`). Never includes a token. */
export const list = query({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<string> => {
    const install = await findInstall(ctx, installToken);
    if (!install) return "[]";
    const owner = await ownerOf(ctx, install._id);
    const connections = await ctx.db
      .query("connections")
      .withIndex("by_installId_and_name", (q) => q.eq("installId", owner))
      .take(MAX_CONNECTIONS);
    return JSON.stringify(connections.map(summary));
  },
});

/** Everything a turn needs to offer and call a connection's tools. Internal: includes the secret. */
export const forTurn = internalQuery({
  args: { installId: v.id("installs") },
  handler: async (ctx, args) => {
    const installId = await ownerOf(ctx, args.installId);
    const connections = await ctx.db
      .query("connections")
      .withIndex("by_installId_and_name", (q) => q.eq("installId", installId))
      .take(MAX_CONNECTIONS);
    return connections.map(({ name, label, url, authorization, tools }) => ({ name, label, url, authorization, tools }));
  },
});

export type TurnConnection = {
  name: string;
  label: string;
  url: string;
  authorization?: string;
  tools: CachedTool[];
};

export const store = internalMutation({
  args: {
    installId: v.id("installs"),
    name: v.string(),
    label: v.string(),
    url: v.string(),
    authorization: v.optional(v.string()),
    tools: v.array(v.object({ name: v.string(), description: v.string(), inputSchema: v.string() })),
  },
  handler: async (ctx, args): Promise<{ ok: true } | { ok: false; error: string }> => {
    // A connection is the person's: every device of theirs can use it.
    const row = { ...args, installId: await ownerOf(ctx, args.installId) };
    const existing = await ctx.db
      .query("connections")
      .withIndex("by_installId_and_name", (q) => q.eq("installId", row.installId))
      .take(MAX_CONNECTIONS);
    const same = existing.find((connection) => connection.name === row.name);
    if (same) {
      await ctx.db.replace("connections", same._id, row);
      return { ok: true };
    }
    if (existing.length >= MAX_CONNECTIONS) {
      return { ok: false, error: `You can have ${MAX_CONNECTIONS} connections. Remove one first.` };
    }
    await ctx.db.insert("connections", row);
    return { ok: true };
  },
});

/**
 * Connect a service: check the address, ask it what tools it has, and save
 * it. Called from Safe Mode. Adding one with the same name replaces it, which
 * is also how its tool list is refreshed.
 */
export const add = action({
  args: { installToken: v.string(), label: v.string(), url: v.string(), token: v.optional(v.string()) },
  handler: async (ctx, args): Promise<{ name: string; tools: string[]; skipped: number }> => {
    const fail = (message: string): never => {
      throw new ConvexError({ code: "bad_connection", message });
    };
    const label = args.label.trim().slice(0, 40);
    const slug = slugFor(label);
    if (!slug.ok) return fail(slug.error);
    const url = checkUrl(args.url);
    if (!url.ok) return fail(url.error);
    const token = args.token?.trim();
    if (token && (token.length > 4_000 || /[\r\n]/.test(token))) return fail("That token doesn't look right.");
    const authorization = token ? (/^(bearer|basic) /i.test(token) ? token : `Bearer ${token}`) : undefined;

    const { installId }: { installId: Id<"installs"> } = await ctx.runMutation(internal.installs.ensure, {
      tokenHash: await hashToken(args.installToken),
    });
    const perInstall = await limiter.limit(ctx, "connectPerInstall", { key: installId });
    const global = perInstall.ok ? await limiter.limit(ctx, "connectGlobal") : perInstall;
    if (!perInstall.ok || !global.ok) return fail("Too many connection attempts. Try again later.");

    let listed;
    try {
      listed = await withClient({ url: url.value, authorization }, CONNECT_TIMEOUT_MS, (client) => client.listTools());
    } catch (error) {
      console.warn("connection failed", error);
      return fail("Couldn't connect. Check the address and token; the service has to speak MCP over HTTP.");
    }
    const { tools, skipped } = cacheableTools(listed.tools);
    if (tools.length === 0) return fail("Connected, but the service offers no tools Mote can use.");

    const stored: { ok: true } | { ok: false; error: string } = await ctx.runMutation(internal.connections.store, {
      installId,
      name: slug.value,
      label,
      url: url.value,
      authorization,
      tools,
    });
    if (!stored.ok) return fail(stored.error);
    return { name: slug.value, tools: tools.map((tool) => tool.name), skipped };
  },
});

/** Disconnect a service. Its token is deleted with it. */
export const remove = mutation({
  args: { installToken: v.string(), name: v.string() },
  handler: async (ctx, args): Promise<null> => {
    const install = await findInstall(ctx, args.installToken);
    if (!install) return null;
    const owner = await ownerOf(ctx, install._id);
    const connection = await ctx.db
      .query("connections")
      .withIndex("by_installId_and_name", (q) => q.eq("installId", owner).eq("name", args.name))
      .unique();
    if (connection) await ctx.db.delete("connections", connection._id);
    return null;
  },
});
