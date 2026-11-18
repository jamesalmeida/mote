import { listMessages } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import { query } from "./_generated/server";
import { findInstall, ownerOf, threadOf } from "./identity";

const MAX_MESSAGES = 200;
/** The most an export asks for. */
const MAX_EXPORTED = 1_000;

/** Addresses of the pictures in a message, for thumbnails in the history list. */
export function imagesIn(content: unknown): string[] {
  if (!Array.isArray(content)) return [];
  return content.flatMap((part) => {
    if (typeof part !== "object" || part === null || (part as { type?: unknown }).type !== "image") return [];
    const image = (part as { image?: unknown }).image;
    const address = image instanceof URL ? image.href : image;
    return typeof address === "string" && /^https:\/\//.test(address) ? [address] : [];
  });
}

type Listed = { id: string; role: "user" | "assistant"; at: number } & Record<string, unknown>;

/** Each shown panel on the first answer made after it; the rest of the list as it was. Pure. */
export function attachShown<T extends Listed>(messages: T[], shown: { id: string; title: string; at: number }[]): (T & { shown?: { id: string; title: string }[] })[] {
  const byMessage = new Map<string, { id: string; title: string }[]>();
  for (const item of [...shown].sort((a, b) => a.at - b.at)) {
    const answer = messages.find((m) => m.role === "assistant" && m.at >= item.at);
    if (!answer) continue;
    byMessage.set(answer.id, [...(byMessage.get(answer.id) ?? []), { id: item.id, title: item.title || "What I showed" }]);
  }
  return messages.map((m) => (byMessage.has(m.id) ? { ...m, shown: byMessage.get(m.id) } : m));
}

/**
 * The conversation so far, oldest first, for a list of the `chat` source. Tool
 * traffic is left out: this is what was said, not how it was done.
 * Returned as a JSON string (see `canvas.get`).
 *
 * The list on screen follows the newest `MAX_MESSAGES`. An export asks once,
 * with `limit`, for more of it.
 */
export const list = query({
  args: { installToken: v.string(), limit: v.optional(v.number()) },
  handler: async (ctx, { installToken, limit }): Promise<string> => {
    const install = await findInstall(ctx, installToken);
    if (!install) return "[]";
    const { page } = await listMessages(ctx, components.agent, {
      threadId: await threadOf(ctx, install),
      paginationOpts: { numItems: Math.min(Math.max(Math.floor(limit ?? MAX_MESSAGES), 1), MAX_EXPORTED), cursor: null },
      excludeToolMessages: true,
    });
    const messages = page
      .map((doc) => ({ doc, images: imagesIn(doc.message?.content) }))
      .filter(
        ({ doc, images }) =>
          (doc.message?.role === "user" || doc.message?.role === "assistant") && (doc.text?.trim() || images.length),
      )
      .map(({ doc, images }) => ({
        id: doc._id,
        role: doc.message!.role as "user" | "assistant",
        text: (doc.text ?? "").trim(),
        images,
        at: doc._creationTime,
        model: doc.message!.role === "assistant" ? (doc.model ?? null) : null,
      }))
      .reverse();
    // What was shown on screen with an answer, and since closed: attached to
    // the first answer made after it, so the history can show it again.
    const owner = await ownerOf(ctx, install._id);
    const oldest = messages[0]?.at ?? Date.now();
    const shown = await ctx.db
      .query("shown")
      .withIndex("by_installId_and_at", (q) => q.eq("installId", owner).gte("at", oldest - 60_000))
      .take(200);
    return JSON.stringify(attachShown(messages, shown.map((s) => ({ id: s._id, title: s.title, at: s.at }))));
  },
});
