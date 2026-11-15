import { listMessages } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import { query } from "./_generated/server";
import { findInstall } from "./identity";

const MAX_MESSAGES = 200;

/**
 * The conversation so far, oldest first, for a `chat.history` list. Tool
 * traffic is left out: this is what was said, not how it was done.
 * Returned as a JSON string (see `canvas.get`).
 */
export const list = query({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<string> => {
    const install = await findInstall(ctx, installToken);
    if (!install) return "[]";
    const { page } = await listMessages(ctx, components.agent, {
      threadId: install.threadId,
      paginationOpts: { numItems: MAX_MESSAGES, cursor: null },
      excludeToolMessages: true,
    });
    const messages = page
      .filter((doc) => (doc.message?.role === "user" || doc.message?.role === "assistant") && doc.text?.trim())
      .map((doc) => ({
        id: doc._id,
        role: doc.message!.role as "user" | "assistant",
        text: doc.text!.trim(),
        at: doc._creationTime,
        model: doc.message!.role === "assistant" ? (doc.model ?? null) : null,
      }))
      .reverse();
    return JSON.stringify(messages);
  },
});
