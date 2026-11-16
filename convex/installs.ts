import { createThread } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, mutation, type MutationCtx } from "./_generated/server";
import { nextBatch } from "./changes";
import { hashToken, ownerOf } from "./identity";
import { MAX_MEMORIES } from "./memories";
import { BUILTIN_SETTINGS, MAX_CUSTOM_SETTINGS } from "./settings";

async function findOrCreate(ctx: MutationCtx, tokenHash: string): Promise<Doc<"installs">> {
  const existing = await ctx.db
    .query("installs")
    .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
    .unique();
  if (existing) return existing;
  const threadId = await createThread(ctx, components.agent, { title: "Mote" });
  const installId = await ctx.db.insert("installs", { tokenHash, threadId });
  return (await ctx.db.get("installs", installId))!;
}

/**
 * Find the install for a token hash, creating it (and its conversation thread)
 * on first contact. Also hands out the undo batch for the turn that is about
 * to run. Internal: callers hash the app's secret themselves and never pass
 * an install id in from the client.
 */
export const ensure = internalMutation({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }) => {
    const install = await findOrCreate(ctx, tokenHash);
    return { installId: install._id, threadId: install.threadId, batch: await nextBatch(ctx, install._id) };
  },
});

/**
 * Hand a device's own memories and settings over to the home it is joining.
 * Where both have the same thing, the home's stays: it is what the person's
 * other devices are already using.
 */
async function moveIn(ctx: MutationCtx, from: Id<"installs">, home: Id<"installs">) {
  const known = await ctx.db
    .query("memories")
    .withIndex("by_installId", (q) => q.eq("installId", home))
    .take(MAX_MEMORIES);
  const texts = new Set(known.map((row) => row.text.toLowerCase()));
  const mine = await ctx.db
    .query("memories")
    .withIndex("by_installId", (q) => q.eq("installId", from))
    .take(MAX_MEMORIES);
  let memories = 0;
  for (const row of mine) {
    if (texts.has(row.text.toLowerCase()) || texts.size >= MAX_MEMORIES) {
      await ctx.db.delete("memories", row._id);
      continue;
    }
    texts.add(row.text.toLowerCase());
    await ctx.db.patch("memories", row._id, { installId: home });
    memories++;
  }

  const most = BUILTIN_SETTINGS.length + MAX_CUSTOM_SETTINGS;
  const theirs = await ctx.db
    .query("settings")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", home))
    .take(most);
  const keys = new Set(theirs.map((row) => row.key));
  let added = theirs.filter((row) => row.custom).length;
  const own = await ctx.db
    .query("settings")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", from))
    .take(most);
  let settings = 0;
  for (const row of own) {
    if (keys.has(row.key) || (row.custom && added >= MAX_CUSTOM_SETTINGS)) {
      await ctx.db.delete("settings", row._id);
      continue;
    }
    if (row.custom) added++;
    await ctx.db.patch("settings", row._id, { installId: home });
    settings++;
  }
  return { memories, settings };
}

/**
 * The app says which person this device belongs to, by presenting the secret
 * the person's devices have in common. The first device to present a secret
 * becomes the home; every later one starts using the home's memories and
 * settings, bringing its own along. Saying it again changes nothing.
 *
 * Whoever holds the secret can join, so it is as private as the install
 * token: the app keeps it in the Keychain and the server keeps only its hash.
 */
export const join = mutation({
  args: { installToken: v.string(), person: v.string() },
  handler: async (ctx, args): Promise<{ status: "first" | "same" | "joined"; memories: number; settings: number }> => {
    const install = await findOrCreate(ctx, await hashToken(args.installToken));
    const secretHash = await hashToken(args.person);
    const current = await ownerOf(ctx, install._id);

    const person = await ctx.db
      .query("people")
      .withIndex("by_secretHash", (q) => q.eq("secretHash", secretHash))
      .unique();
    if (!person) {
      await ctx.db.insert("people", { secretHash, homeId: current });
      return { status: "first", memories: 0, settings: 0 };
    }

    const home = await ownerOf(ctx, person.homeId);
    if (home === current) return { status: "same", memories: 0, settings: 0 };

    // Only a device that was on its own has anything to bring. One leaving
    // another group leaves that group's things where they are.
    const moved = current === install._id ? await moveIn(ctx, install._id, home) : { memories: 0, settings: 0 };
    await ctx.db.patch("installs", install._id, { homeId: home });
    return { status: "joined", ...moved };
  },
});
