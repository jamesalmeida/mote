import { ConvexError } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx, QueryCtx } from "./_generated/server";

/** SHA-256 of the app's Keychain secret; the only form the server stores. */
export async function hashToken(installToken: string): Promise<string> {
  if (installToken.length < 32 || installToken.length > 128) {
    throw new ConvexError({ code: "bad_token", message: "Invalid install token." });
  }
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(installToken));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

/** The install behind a token, or null if this app has never taken a turn. */
export async function findInstall(ctx: QueryCtx | MutationCtx, installToken: string): Promise<Doc<"installs"> | null> {
  const tokenHash = await hashToken(installToken);
  return await ctx.db
    .query("installs")
    .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
    .unique();
}

/**
 * Whose things an install uses: its screen, conversation, settings, memories,
 * connections and undo log. On its own, its own. Once the person's devices
 * have found each other (see `installs.join`), every one of them uses the
 * first device's, so there is one set of rows and nothing to keep in step.
 *
 * What stays with each device is what only that device can do or be: requests
 * to the phone (`deviceActions`), its routines and push address, the pictures
 * it uploads, and its rate limits.
 */
export async function ownerOf(ctx: QueryCtx | MutationCtx, installId: Id<"installs">): Promise<Id<"installs">> {
  let owner = installId;
  // A home can itself have moved to another home; a few hops is more than ever happens.
  for (let hop = 0; hop < 4; hop++) {
    const install = await ctx.db.get("installs", owner);
    if (!install?.homeId) return owner;
    owner = install.homeId;
  }
  return owner;
}

/** The conversation an install takes part in: its home's, once it has one. */
export async function threadOf(ctx: QueryCtx | MutationCtx, install: Doc<"installs">): Promise<string> {
  if (!install.homeId) return install.threadId;
  const home = await ctx.db.get("installs", await ownerOf(ctx, install._id));
  return home?.threadId ?? install.threadId;
}
