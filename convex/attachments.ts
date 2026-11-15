import { HOUR, MINUTE, RateLimiter } from "@convex-dev/rate-limiter";
import { ConvexError, v } from "convex/values";
import { components, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, type ActionCtx } from "./_generated/server";
import { hashToken } from "./identity";

/**
 * Images the person sends Mote: attached in the app, or shared to it from
 * another app. The app shrinks an image, uploads it to `POST /upload`, and
 * names the returned id in the turn that goes with it.
 *
 * The bytes live in Convex file storage. A row here records whose they are,
 * so one install can never attach another's image by guessing an id.
 */
export const MAX_IMAGE_BYTES = 6 * 1024 * 1024;
export const MAX_IMAGES_PER_TURN = 4;
export const IMAGE_TYPES = ["image/jpeg", "image/png", "image/webp"] as const;

const limiter = new RateLimiter(components.rateLimiter, {
  uploadsPerInstall: { kind: "token bucket", rate: 30, period: MINUTE, capacity: 12 },
  uploadsGlobal: { kind: "fixed window", rate: 2_000, period: HOUR },
});

/** Whether an upload is acceptable, before anything is stored. Pure, so it can be tested. */
export function checkUpload(mediaType: string | null, bytes: number): { ok: true; mediaType: string } | { ok: false; code: string; message: string } {
  const type = (mediaType ?? "").split(";")[0].trim().toLowerCase();
  if (!(IMAGE_TYPES as readonly string[]).includes(type)) {
    return { ok: false, code: "bad_type", message: "Only JPEG, PNG and WebP images can be sent." };
  }
  if (bytes === 0) return { ok: false, code: "empty", message: "The image was empty." };
  if (bytes > MAX_IMAGE_BYTES) return { ok: false, code: "too_large", message: "That image is too large." };
  return { ok: true, mediaType: type };
}

/** Which of the named attachments a turn may use: at most four, each once, in the order given. */
export function attachmentIds(raw: unknown): { ok: true; ids: string[] } | { ok: false; message: string } {
  if (raw === undefined || raw === null) return { ok: true, ids: [] };
  if (!Array.isArray(raw) || raw.some((id) => typeof id !== "string")) {
    return { ok: false, message: "attachments must be a list of ids." };
  }
  const ids = [...new Set(raw as string[])];
  if (ids.length > MAX_IMAGES_PER_TURN) return { ok: false, message: `At most ${MAX_IMAGES_PER_TURN} images can go with one message.` };
  return { ok: true, ids };
}

/** Find or create the install, and count the upload against its limits. */
export const admit = internalMutation({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }): Promise<{ ok: true; installId: Id<"installs"> } | { ok: false }> => {
    // Sharing to Mote can be the very first thing someone does with it.
    const install: { installId: Id<"installs"> } = await ctx.runMutation(internal.installs.ensure, { tokenHash });
    const perInstall = await limiter.limit(ctx, "uploadsPerInstall", { key: install.installId });
    const global = perInstall.ok ? await limiter.limit(ctx, "uploadsGlobal") : perInstall;
    if (!perInstall.ok || !global.ok) return { ok: false };
    return { ok: true, installId: install.installId };
  },
});

export const record = internalMutation({
  args: { installId: v.id("installs"), storageId: v.id("_storage"), mediaType: v.string(), bytes: v.number() },
  handler: async (ctx, args): Promise<Id<"attachments">> => ctx.db.insert("attachments", args),
});

export type TurnImage = { url: string; mediaType: string };

/** The images a turn named, as addresses a model can fetch. Anything not this install's is refused. */
export const forTurn = internalQuery({
  args: { installId: v.id("installs"), ids: v.array(v.string()) },
  handler: async (ctx, { installId, ids }): Promise<TurnImage[] | null> => {
    const images: TurnImage[] = [];
    for (const raw of ids) {
      const id = ctx.db.normalizeId("attachments", raw);
      const attachment = id ? await ctx.db.get("attachments", id) : null;
      if (!attachment || attachment.installId !== installId) return null;
      const url = await ctx.storage.getUrl(attachment.storageId);
      if (!url) return null;
      images.push({ url, mediaType: attachment.mediaType });
    }
    return images;
  },
});

/** Store one uploaded image and return the id a turn can name. Throws `ConvexError` with a `code` when refused. */
export async function receive(ctx: ActionCtx, args: { installToken: string; mediaType: string | null; body: Blob }): Promise<string> {
  const checked = checkUpload(args.mediaType, args.body.size);
  if (!checked.ok) throw new ConvexError({ code: checked.code, message: checked.message });

  const admitted = await ctx.runMutation(internal.attachments.admit, { tokenHash: await hashToken(args.installToken) });
  if (!admitted.ok) throw new ConvexError({ code: "rate_limited", message: "Too many images at once. Try again in a moment." });

  const storageId = await ctx.storage.store(new Blob([await args.body.arrayBuffer()], { type: checked.mediaType }));
  return await ctx.runMutation(internal.attachments.record, {
    installId: admitted.installId,
    storageId,
    mediaType: checked.mediaType,
    bytes: args.body.size,
  });
}
