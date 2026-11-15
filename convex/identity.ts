import { ConvexError } from "convex/values";
import type { Doc } from "./_generated/dataModel";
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
