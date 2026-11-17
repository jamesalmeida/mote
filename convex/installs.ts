import { createThread } from "@convex-dev/agent";
import { v } from "convex/values";
import { components } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, mutation, type MutationCtx } from "./_generated/server";
import { nextBatch, writeComponent } from "./changes";
import { MAX_CONNECTIONS } from "./connectionRules";
import { hashToken, ownerOf, threadOf } from "./identity";
import { actionsOf, MAX_COMPONENTS } from "./layout";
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
    return { installId: install._id, threadId: await threadOf(ctx, install), batch: await nextBatch(ctx, install._id) };
  },
});

/**
 * Hand what a device has of its own over to the home it is joining: its
 * memories, settings, screen and connections. Where both have the same
 * thing, the home's stays: it is what the person's other devices are already
 * using. Nothing is left under the device, so doing it again moves nothing.
 *
 * Its conversation can't be merged into another and stays where it was,
 * unseen: from here on the device shows and adds to the home's.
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
  return { memories, settings, screen: await moveScreen(ctx, from, home), connections: await moveConnections(ctx, from, home) };
}

/**
 * The parts of a device's screen the home doesn't already have, by key, as
 * long as what they sit in or open comes too. They arrive as one undo batch,
 * so "undo" on any device takes them back off.
 */
async function moveScreen(ctx: MutationCtx, from: Id<"installs">, home: Id<"installs">): Promise<number> {
  const mine = await ctx.db
    .query("components")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", from))
    .take(MAX_COMPONENTS + 10);
  if (mine.length === 0) return 0;
  const theirs = await ctx.db
    .query("components")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", home))
    .take(MAX_COMPONENTS + 10);
  const taken = new Set(theirs.map((row) => row.key));
  const isContainer = (type: string) => type === "panel" || type === "section" || type === "stack";
  const containers = new Set(theirs.filter((row) => isContainer(row.type)).map((row) => row.key));
  const panels = new Set(theirs.filter((row) => row.type === "panel").map((row) => row.key));
  let room = MAX_COMPONENTS - theirs.length;
  const batch = await nextBatch(ctx, home);
  let moved = 0;
  // Outermost first, so what sits inside something or opens a panel can tell whether that is coming.
  const depth = (row: (typeof mine)[number]) => {
    let level = 0;
    for (let at = row; at.parent && level < 8; level++) {
      const up = mine.find((r) => r.key === at.parent);
      if (!up) break;
      at = up;
    }
    return level;
  };
  // Panels before anything, since a button anywhere may open one.
  const rank = (row: (typeof mine)[number]) => (row.type === "panel" ? -1 : depth(row));
  for (const row of [...mine].sort((a, b) => rank(a) - rank(b))) {
    const { _id, _creationTime, installId, ...component } = row;
    const placed = !component.parent || containers.has(component.parent);
    const opens = actionsOf(component).every((action) => action.kind !== "open" || (action.panel !== undefined && panels.has(action.panel)));
    if (!taken.has(component.key) && placed && opens && room > 0) {
      await writeComponent(ctx, home, batch, component.key, component);
      taken.add(component.key);
      if (isContainer(component.type)) containers.add(component.key);
      if (component.type === "panel") panels.add(component.key);
      room--;
      moved++;
    }
    await ctx.db.delete("components", _id);
  }
  return moved;
}

/** A device's connections the home has none of by that name. A token it no longer needs is deleted, not left lying. */
async function moveConnections(ctx: MutationCtx, from: Id<"installs">, home: Id<"installs">): Promise<number> {
  const mine = await ctx.db
    .query("connections")
    .withIndex("by_installId_and_name", (q) => q.eq("installId", from))
    .take(MAX_CONNECTIONS);
  if (mine.length === 0) return 0;
  const theirs = await ctx.db
    .query("connections")
    .withIndex("by_installId_and_name", (q) => q.eq("installId", home))
    .take(MAX_CONNECTIONS);
  const names = new Set(theirs.map((row) => row.name));
  let moved = 0;
  for (const row of mine) {
    if (names.has(row.name) || names.size >= MAX_CONNECTIONS) {
      await ctx.db.delete("connections", row._id);
      continue;
    }
    names.add(row.name);
    await ctx.db.patch("connections", row._id, { installId: home });
    moved++;
  }
  return moved;
}

/**
 * The app says which person this device belongs to, by presenting the secret
 * the person's devices have in common. The first device to present a secret
 * becomes the home; every later one starts using the home's screen,
 * conversation, settings, memories and connections, bringing its own along
 * (see `moveIn`). Saying it again changes nothing.
 *
 * Whoever holds the secret can join, so it is as private as the install
 * token: the app keeps it in the Keychain and the server keeps only its hash.
 */
export const join = mutation({
  args: { installToken: v.string(), person: v.string() },
  handler: async (ctx, args): Promise<Joined> => {
    const install = await findOrCreate(ctx, await hashToken(args.installToken));
    const secretHash = await hashToken(args.person);
    const current = await ownerOf(ctx, install._id);

    const person = await ctx.db
      .query("people")
      .withIndex("by_secretHash", (q) => q.eq("secretHash", secretHash))
      .unique();
    if (!person) {
      await ctx.db.insert("people", { secretHash, homeId: current });
      return { status: "first", ...NOTHING };
    }

    const home = await ownerOf(ctx, person.homeId);
    // Only what is under the device itself is brought; one leaving another
    // group leaves that group's things where they are. A device that joined
    // when only memories and settings were shared still has a screen of its
    // own, which comes across the next time it says who it is.
    const moved = install._id === home ? NOTHING : await moveIn(ctx, install._id, home);
    if (home === current) return { status: "same", ...moved };
    await ctx.db.patch("installs", install._id, { homeId: home });
    return { status: "joined", ...moved };
  },
});

/** What a device brought with it. */
type Joined = { status: "first" | "same" | "joined"; memories: number; settings: number; screen: number; connections: number };
const NOTHING = { memories: 0, settings: 0, screen: 0, connections: 0 };
