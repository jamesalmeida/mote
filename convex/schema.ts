import { defineSchema, defineTable } from "convex/server";
import { v } from "convex/values";

export default defineSchema({
  /**
   * One row per app install. Identity is anonymous for now: the app holds a
   * random secret in its Keychain and we store only its SHA-256. Sign in with
   * Apple later attaches a real account to the same row.
   *
   * Conversation history lives in the agent component's thread (`threadId`),
   * not here.
   */
  installs: defineTable({
    tokenHash: v.string(),
    threadId: v.string(),
    /** Built-in "which model answers" setting, as `provider:model`. Unset = default. */
    model: v.optional(v.string()),
  }).index("by_tokenHash", ["tokenHash"]),
});
