import { createThread } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import { internalMutation, internalQuery } from "./_generated/server";

/**
 * Find the install for a token hash, creating it (and its conversation thread)
 * on first contact. Internal: callers hash the app's secret themselves and
 * never pass an install id in from the client.
 */
export const ensure = internalMutation({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }) => {
    const existing = await ctx.db
      .query("installs")
      .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
      .unique();
    if (existing) {
      return { installId: existing._id, threadId: existing.threadId, model: existing.model ?? null };
    }
    const threadId = await createThread(ctx, components.agent, { title: "Mote" });
    const installId = await ctx.db.insert("installs", { tokenHash, threadId });
    return { installId, threadId, model: null };
  },
});

/** Change the built-in "which model answers" setting for an install. */
export const setModel = internalMutation({
  args: { installId: v.id("installs"), model: v.union(v.string(), v.null()) },
  handler: async (ctx, { installId, model }) => {
    await ctx.db.patch("installs", installId, { model: model ?? undefined });
    return null;
  },
});

/** The install's chosen model, or null when it is on the default. */
export const getModel = internalQuery({
  args: { installId: v.id("installs") },
  handler: async (ctx, { installId }) => {
    const install = await ctx.db.get("installs", installId);
    return install?.model ?? null;
  },
});
