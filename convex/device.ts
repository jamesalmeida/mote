import { ConvexError, v } from "convex/values";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type ActionCtx } from "./_generated/server";
import { findInstall } from "./identity";

/**
 * The bridge to the phone. The server can't read a calendar; the app can.
 * A turn calls `askPhone`, which queues a request, waits for the app to carry
 * it out, and returns what the app reported.
 */

/** How many requests the app is handed at once. A turn makes one or two. */
const MAX_PENDING = 10;

export type PhoneAnswer = { ok: true; result: unknown } | { ok: false; error: string };

export const enqueue = internalMutation({
  args: { installId: v.id("installs"), tool: v.string(), args: v.string() },
  handler: async (ctx, args): Promise<Id<"deviceActions">> =>
    await ctx.db.insert("deviceActions", { ...args, status: "pending" }),
});

export const outcome = internalQuery({
  args: { id: v.id("deviceActions") },
  handler: async (ctx, { id }) => {
    const action = await ctx.db.get("deviceActions", id);
    return action ? { status: action.status, result: action.result ?? null } : null;
  },
});

/** Give up on a request the phone never answered, so the app can't run it late. */
export const abandon = internalMutation({
  args: { id: v.id("deviceActions") },
  handler: async (ctx, { id }): Promise<null> => {
    const action = await ctx.db.get("deviceActions", id);
    if (action?.status === "pending") {
      await ctx.db.patch("deviceActions", id, { status: "failed", result: "The phone did not answer in time." });
    }
    return null;
  },
});

/**
 * Ask the phone to do something and wait for its answer. Used inside model
 * tools, so failures come back as values the model can explain, not throws.
 *
 * The default wait covers a permission prompt: the first calendar request
 * stops for the person to tap Allow.
 */
export async function askPhone(
  ctx: ActionCtx,
  installId: Id<"installs">,
  tool: string,
  args: Record<string, unknown>,
  timeoutMs = 30_000,
): Promise<PhoneAnswer> {
  const id = await ctx.runMutation(internal.device.enqueue, { installId, tool, args: JSON.stringify(args) });
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    await new Promise((resolve) => setTimeout(resolve, 250));
    const state = await ctx.runQuery(internal.device.outcome, { id });
    if (!state || state.status === "pending") continue;
    if (state.status === "failed") return { ok: false, error: state.result ?? "The phone couldn't do that." };
    try {
      return { ok: true, result: state.result ? JSON.parse(state.result) : null };
    } catch {
      return { ok: false, error: "The phone sent back something unreadable." };
    }
  }
  await ctx.runMutation(internal.device.abandon, { id });
  return {
    ok: false,
    error:
      "The phone didn't answer in time, so this was not done. Mote has to be open on the phone, and may be waiting on a permission prompt; once they have answered it, try again.",
  };
}

/**
 * Live list of what the phone has been asked to do, oldest first, as a JSON
 * string (see `canvas.get`). The app watches this while it is in front.
 */
export const pending = query({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<string> => {
    const install = await findInstall(ctx, installToken);
    if (!install) return "[]";
    const actions = await ctx.db
      .query("deviceActions")
      .withIndex("by_installId_and_status", (q) => q.eq("installId", install._id).eq("status", "pending"))
      .take(MAX_PENDING);
    return JSON.stringify(
      actions.map((action) => ({ id: action._id, tool: action.tool, args: action.args, at: action._creationTime })),
    );
  },
});

/** The app reports how a request went. Only the owning install can, and only once. */
export const complete = mutation({
  args: { installToken: v.string(), id: v.id("deviceActions"), ok: v.boolean(), result: v.string() },
  handler: async (ctx, args): Promise<null> => {
    const install = await findInstall(ctx, args.installToken);
    const action = await ctx.db.get("deviceActions", args.id);
    if (!install || !action || action.installId !== install._id) {
      throw new ConvexError({ code: "not_found", message: "No such request." });
    }
    // Late answers to an abandoned request are dropped rather than rewriting history.
    if (action.status !== "pending") return null;
    if (args.result.length > 100_000) {
      await ctx.db.patch("deviceActions", args.id, { status: "failed", result: "The phone's answer was too large." });
      return null;
    }
    await ctx.db.patch("deviceActions", args.id, { status: args.ok ? "done" : "failed", result: args.result });
    return null;
  },
});
