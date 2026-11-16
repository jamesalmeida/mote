import { ConvexError, v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { nextBatch, undoLatest, writeComponent, type Undone } from "./changes";
import { findInstall, ownerOf } from "./identity";
import { buildComponent, danglingButtons, MAX_COMPONENTS, removalSet, sortComponents, type Component } from "./layout";
import { loadSettings, type SettingView } from "./settings";

/** What the app draws: the person's components plus every setting's current value. */
export type CanvasState = { components: Component[]; settings: SettingView[] };

function toComponent(doc: Doc<"components">): Component {
  const { _id, _creationTime, installId, ...component } = doc;
  return component;
}

/** The screen an install shows: its home's, once the person's devices have found each other. */
async function loadDocs(ctx: QueryCtx | MutationCtx, asking: Id<"installs">): Promise<Doc<"components">[]> {
  const installId = await ownerOf(ctx, asking);
  return await ctx.db
    .query("components")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", installId))
    .take(MAX_COMPONENTS + 10);
}

export async function loadCanvas(ctx: QueryCtx | MutationCtx, installId: Id<"installs"> | null): Promise<CanvasState> {
  const docs = installId ? await loadDocs(ctx, installId) : [];
  return { components: sortComponents(docs.map(toComponent)), settings: await loadSettings(ctx, installId) };
}

/**
 * Live canvas for the app. Returned as a JSON string so the Swift client
 * decodes it with plain `JSONDecoder` instead of Convex's number encoding.
 * An app that has never taken a turn gets an empty canvas and default settings.
 */
export const get = query({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<string> => {
    const install = await findInstall(ctx, installToken);
    return JSON.stringify(await loadCanvas(ctx, install?._id ?? null));
  },
});

/** The same state for the turn action, which puts it in front of the model. */
export const snapshot = internalQuery({
  args: { installId: v.id("installs") },
  handler: async (ctx, { installId }): Promise<CanvasState> => loadCanvas(ctx, installId),
});

const actionInput = v.object({
  kind: v.string(),
  panel: v.optional(v.string()),
  text: v.optional(v.string()),
  key: v.optional(v.string()),
  value: v.optional(v.union(v.string(), v.boolean())),
  from: v.optional(v.string()),
});

/** Create a component, or replace the one with the same key. Explains rather than throws when the request is invalid. */
export const setComponent = internalMutation({
  args: {
    installId: v.id("installs"),
    batch: v.number(),
    component: v.object({
      key: v.string(),
      type: v.string(),
      slot: v.optional(v.string()),
      parent: v.optional(v.string()),
      order: v.optional(v.number()),
      label: v.optional(v.string()),
      icon: v.optional(v.string()),
      text: v.optional(v.string()),
      source: v.optional(v.string()),
      style: v.optional(v.string()),
      settingKey: v.optional(v.string()),
      attach: v.optional(v.boolean()),
      action: v.optional(actionInput),
    }),
  },
  handler: async (ctx, args): Promise<{ ok: true; component: Component } | { ok: false; error: string }> => {
    const docs = await loadDocs(ctx, args.installId);
    const built = buildComponent(args.component, docs.map(toComponent), await loadSettings(ctx, args.installId));
    if (!built.ok) return built;
    await writeComponent(ctx, args.installId, args.batch, built.component.key, built.component);
    return built;
  },
});

/** Remove a component; removing a panel removes what's inside it too. */
export const removeComponent = internalMutation({
  args: { installId: v.id("installs"), batch: v.number(), key: v.string() },
  handler: async (
    ctx,
    args,
  ): Promise<{ ok: true; removed: string[]; buttonsLeftPointingAtIt: string[] } | { ok: false; error: string }> => {
    const docs = await loadDocs(ctx, args.installId);
    const existing = docs.map(toComponent);
    const removed = removalSet(args.key, existing);
    if (removed.length === 0) {
      const known = existing.map((c) => c.key).join(", ") || "none";
      return { ok: false, error: `There is no component called "${args.key}". Existing keys: ${known}.` };
    }
    for (const key of removed) await writeComponent(ctx, args.installId, args.batch, key, null);
    return { ok: true, removed, buttonsLeftPointingAtIt: danglingButtons(removed, existing) };
  },
});

async function clearCanvas(ctx: MutationCtx, installId: Id<"installs">, batch: number): Promise<number> {
  const docs = await loadDocs(ctx, installId);
  for (const doc of docs) await writeComponent(ctx, installId, batch, doc.key, null);
  return docs.length;
}

/** Revert the latest batch of changes, to components and settings alike. */
export const undo = internalMutation({
  args: { installId: v.id("installs") },
  handler: async (ctx, { installId }): Promise<{ undone: Undone[] } | { undone: []; note: string }> => {
    const undone = await undoLatest(ctx, installId);
    return undone.length ? { undone } : { undone: [], note: "There was nothing left to undo." };
  },
});

export const reset = internalMutation({
  args: { installId: v.id("installs"), batch: v.number() },
  handler: async (ctx, args): Promise<{ removed: number }> => ({
    removed: await clearCanvas(ctx, args.installId, args.batch),
  }),
});

async function requireInstall(ctx: MutationCtx, installToken: string): Promise<Id<"installs">> {
  const install = await findInstall(ctx, installToken);
  if (!install) throw new ConvexError({ code: "no_install", message: "Nothing to change yet." });
  return install._id;
}

/** Safe Mode: undo the last change (screen or settings) without going through the model. */
export const undoFromApp = mutation({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<{ undone: number }> => ({
    undone: (await undoLatest(ctx, await requireInstall(ctx, installToken))).length,
  }),
});

/** Safe Mode: back to a blank canvas. Itself undoable. Settings and history are untouched. */
export const resetFromApp = mutation({
  args: { installToken: v.string() },
  handler: async (ctx, { installToken }): Promise<{ removed: number }> => {
    const installId = await requireInstall(ctx, installToken);
    return { removed: await clearCanvas(ctx, installId, await nextBatch(ctx, installId)) };
  },
});
