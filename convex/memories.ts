import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { findInstall, ownerOf } from "./identity";

/**
 * What Mote remembers about a person between conversations: short facts, one
 * each, that the model saved because the person asked or because they are
 * worth knowing next time (a name, a preference, a recurring thing).
 *
 * The model sees them in its prompt every turn. Up to `ALWAYS_SHOWN` it sees
 * all of them; past that, Jev picks the ones that bear on the message (see
 * `route.ts`) and the rest are reachable through `search_memories`.
 *
 * They belong to the person, not the device: every function here goes by
 * `ownerOf`, so a person's devices that have found each other share one set.
 */
export const MAX_MEMORIES = 300;
export const MAX_MEMORY_CHARS = 300;
/** How many fit in the prompt without choosing between them. */
export const ALWAYS_SHOWN = 40;
/** How sure Jev must be that a memory bears on the message for it to be shown. */
export const RELEVANT = 0.3;
/** The newest few are shown whatever Jev says: they are the likeliest to be referred to. */
const NEWEST_KEPT = 8;

export type Memory = { id: string; text: string; at: number };

/** A memory as it will be stored, or why it can't be. Pure. */
export function clean(text: string): { ok: true; text: string } | { ok: false; message: string } {
  const tidy = text.replace(/\s+/g, " ").trim();
  if (!tidy) return { ok: false, message: "There is nothing to remember in that." };
  if (tidy.length > MAX_MEMORY_CHARS) {
    return { ok: false, message: `Too long for one memory. Keep it to one fact, under ${MAX_MEMORY_CHARS} characters, or split it into several.` };
  }
  return { ok: true, text: tidy };
}

/**
 * Which memories go into the prompt. `relevance` is Jev's view of each one
 * (by id, 0 to 1), or null when it wasn't asked or didn't answer; then the
 * newest are shown, which is the best guess available. Pure.
 */
export function choose(memories: Memory[], relevance: Record<string, number> | null): Memory[] {
  if (memories.length <= ALWAYS_SHOWN) return memories;
  const newestFirst = [...memories].sort((a, b) => b.at - a.at);
  if (!relevance) return newestFirst.slice(0, ALWAYS_SHOWN);
  const newest = newestFirst.slice(0, NEWEST_KEPT);
  const kept = new Set(newest.map((m) => m.id));
  const relevant = newestFirst
    .filter((m) => !kept.has(m.id) && (relevance[m.id] ?? 0) >= RELEVANT)
    .sort((a, b) => (relevance[b.id] ?? 0) - (relevance[a.id] ?? 0))
    .slice(0, ALWAYS_SHOWN - newest.length);
  return [...relevant, ...newest];
}

/** How the prompt lists them. The id in brackets is what `forget_memory` takes. */
export function describe(shown: Memory[], total: number): string {
  if (!total) return "nothing yet";
  const lines = shown.map((m) => `[${m.id}] ${m.text}`).join("\n");
  return shown.length < total
    ? `${lines}\n(These are the ${shown.length} of ${total} that seem to bear on this message. search_memories looks through the rest.)`
    : lines;
}

/** Everything remembered about the person a device belongs to, newest first. */
async function all(ctx: QueryCtx | MutationCtx, asking: Id<"installs">): Promise<Memory[]> {
  const installId = await ownerOf(ctx, asking);
  const rows = await ctx.db
    .query("memories")
    .withIndex("by_installId", (q) => q.eq("installId", installId))
    .order("desc")
    .take(MAX_MEMORIES);
  return rows.map((row) => ({ id: row._id, text: row.text, at: row._creationTime }));
}

export const forInstall = internalQuery({
  args: { installId: v.id("installs") },
  handler: async (ctx, args): Promise<Memory[]> => all(ctx, args.installId),
});

/** The same list for a list of the `memories` source in the app, as a JSON string (see `canvas.get`). */
export const list = query({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<string> => {
    const install = await findInstall(ctx, installToken);
    return JSON.stringify(install ? await all(ctx, install._id) : []);
  },
});

type Saved = { ok: true; id: string; text: string; alreadyKnown?: true } | { ok: false; error: string };

export const add = internalMutation({
  args: { installId: v.id("installs"), text: v.string() },
  handler: async (ctx, { text, ...args }): Promise<Saved> => {
    const installId = await ownerOf(ctx, args.installId);
    const checked = clean(text);
    if (!checked.ok) return { ok: false, error: checked.message };
    const existing = await ctx.db
      .query("memories")
      .withIndex("by_installId", (q) => q.eq("installId", installId))
      .take(MAX_MEMORIES);
    const same = existing.find((row) => row.text.toLowerCase() === checked.text.toLowerCase());
    if (same) return { ok: true, id: same._id, text: same.text, alreadyKnown: true };
    if (existing.length >= MAX_MEMORIES) {
      return { ok: false, error: `Mote can hold ${MAX_MEMORIES} memories and is full. Forget some that no longer matter first.` };
    }
    const id = await ctx.db.insert("memories", { installId, text: checked.text });
    return { ok: true, id, text: checked.text };
  },
});

type Forgotten = { ok: true; forgot: string } | { ok: false; error: string };

async function forget(ctx: MutationCtx, asking: Id<"installs">, id: string): Promise<Forgotten> {
  const installId = await ownerOf(ctx, asking);
  const key = ctx.db.normalizeId("memories", id.trim().replace(/^\[|\]$/g, ""));
  const row = key ? await ctx.db.get(key) : null;
  // Someone else's memory is, to this install, not a memory at all.
  if (!row || row.installId !== installId) {
    return { ok: false, error: "There is no memory with that id. Use an id from the list of what you remember." };
  }
  await ctx.db.delete(row._id);
  return { ok: true, forgot: row.text };
}

export const remove = internalMutation({
  args: { installId: v.id("installs"), id: v.string() },
  handler: async (ctx, { installId, id }): Promise<Forgotten> => forget(ctx, installId, id),
});

/** The person swiped a memory away in a list of the `memories` source (the `memory.forget` command). */
export const forgetFromApp = mutation({
  args: { installToken: v.string(), id: v.string() },
  handler: async (ctx, { installToken, id }): Promise<null> => {
    const install = await findInstall(ctx, installToken);
    if (install) await forget(ctx, install._id, id);
    return null;
  },
});

export const clear = internalMutation({
  args: { installId: v.id("installs") },
  handler: async (ctx, args): Promise<{ ok: true; forgot: number }> => {
    const installId = await ownerOf(ctx, args.installId);
    const rows = await ctx.db
      .query("memories")
      .withIndex("by_installId", (q) => q.eq("installId", installId))
      .take(MAX_MEMORIES);
    for (const row of rows) await ctx.db.delete(row._id);
    return { ok: true, forgot: rows.length };
  },
});

