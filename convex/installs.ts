import { createThread } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import { internalMutation } from "./_generated/server";
import { nextBatch } from "./changes";

/**
 * Find the install for a token hash, creating it (and its conversation thread)
 * on first contact. Also hands out the undo batch for the turn that is about
 * to run. Internal: callers hash the app's secret themselves and never pass
 * an install id in from the client.
 */
export const ensure = internalMutation({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }) => {
    const existing = await ctx.db
      .query("installs")
      .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
      .unique();
    if (existing) {
      return { installId: existing._id, threadId: existing.threadId, batch: await nextBatch(ctx, existing._id) };
    }
    const threadId = await createThread(ctx, components.agent, { title: "Mote" });
    const installId = await ctx.db.insert("installs", { tokenHash, threadId });
    return { installId, threadId, batch: await nextBatch(ctx, installId) };
  },
});
