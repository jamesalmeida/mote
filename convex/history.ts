import { listMessages } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import { query } from "./_generated/server";
import { findInstall, threadOf } from "./identity";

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
    return JSON.stringify(messages);
  },
});
