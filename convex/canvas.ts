import { ConvexError, v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { nextBatch, undoLatest, writeComponent, type Undone } from "./changes";
import { findInstall, ownerOf } from "./identity";
import { buildComponent, danglingButtons, MAX_COMPONENTS, removalSet, resolved, sortComponents, type Component } from "./layout";
import { capabilityFrom, sourcesForApp } from "./vocabulary";
import { loadSettings, type SettingView } from "./settings";

/**
 * The person's components plus every setting's current value. The model is
 * shown them as stored; the app gets them `resolved`, with each list's
 * defaults filled in from its source.
 */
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
    const canvas = await loadCanvas(ctx, install?._id ?? null);
    return JSON.stringify({ ...canvas, components: canvas.components.map(resolved), sources: sourcesForApp() });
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
  value: v.optional(v.union(v.string(), v.boolean(), v.number())),
  source: v.optional(v.string()),
  command: v.optional(v.string()),
  args: v.optional(v.record(v.string(), v.string())),
  confirm: v.optional(v.string()),
});

/** What a tool call may send: loose on purpose, since the rules explain what's wrong in words. */
const componentInput = v.object({
  key: v.string(),
  type: v.string(),
  slot: v.optional(v.string()),
  parent: v.optional(v.string()),
  placement: v.optional(v.string()),
  wide: v.optional(v.object({ slot: v.optional(v.string()), look: v.optional(v.string()), hidden: v.optional(v.boolean()) })),
  order: v.optional(v.number()),
  label: v.optional(v.string()),
  icon: v.optional(v.string()),
  iconOff: v.optional(v.string()),
  text: v.optional(v.string()),
  footer: v.optional(v.string()),
  look: v.optional(v.string()),
  url: v.optional(v.string()),
  bind: v.optional(v.string()),
  value: v.optional(v.number()),
  attach: v.optional(v.boolean()),
  action: v.optional(actionInput),
  items: v.optional(v.array(v.object({ label: v.optional(v.string()), icon: v.optional(v.string()), action: v.optional(actionInput) }))),
  source: v.optional(v.string()),
  row: v.optional(
    v.object({
      icon: v.optional(v.string()),
      title: v.optional(v.string()),
      subtitle: v.optional(v.string()),
      detail: v.optional(v.string()),
      checked: v.optional(v.string()),
      toggle: v.optional(v.string()),
      at: v.optional(v.string()),
      until: v.optional(v.string()),
      tint: v.optional(v.string()),
    }),
  ),
  range: v.optional(v.object({ from: v.optional(v.string()), days: v.optional(v.number()) })),
  temporary: v.optional(v.boolean()),
  tap: v.optional(actionInput),
  swipe: v.optional(
    v.array(v.object({ label: v.optional(v.string()), icon: v.optional(v.string()), destructive: v.optional(v.boolean()), action: v.optional(actionInput) })),
  ),
});

/** What the app on the person's device can draw; see `vocabulary.Capability`. */
export const capabilityInput = v.optional(
  v.object({ parts: v.array(v.string()), sources: v.array(v.string()), commands: v.array(v.string()) }),
);

/** Create a component, or replace the one with the same key. Explains rather than throws when the request is invalid. */
export const setComponent = internalMutation({
  args: { installId: v.id("installs"), batch: v.number(), component: componentInput, can: capabilityInput },
  handler: async (ctx, args): Promise<{ ok: true; component: Component } | { ok: false; error: string }> => {
    const docs = await loadDocs(ctx, args.installId);
    const built = buildComponent(
      args.component,
      docs.map(toComponent),
      await loadSettings(ctx, args.installId),
      capabilityFrom(args.can),
    );
    if (!built.ok) return built;
    await writeComponent(ctx, args.installId, args.batch, built.component.key, built.component);
    return built;
  },
});

/** Remove a component; removing a container removes what's inside it too. */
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

/**
 * A temporary panel was closed: it and what is in it go. Not an undoable
 * change of the person's layout; it was only ever there for one answer.
 */
export const dismissFromApp = mutation({
  args: { installToken: v.string(), key: v.string() },
  handler: async (ctx, { installToken, key }): Promise<{ removed: number }> => {
    const install = await findInstall(ctx, installToken);
    if (!install) return { removed: 0 };
    const docs = await loadDocs(ctx, install._id);
    const panel = docs.find((doc) => doc.key === key);
    if (!panel || panel.type !== "panel" || !panel.temporary) return { removed: 0 };
    const gone = removalSet(key, docs.map(toComponent));
    // Kept, so the answer it belonged to can show it again from the history.
    // One put back from the history is kept already.
    if (!panel.shownFrom) {
      await ctx.db.insert("shown", {
        installId: panel.installId,
        at: panel._creationTime,
        title: panel.text ?? "",
        components: docs.filter((doc) => gone.includes(doc.key)).map(toComponent),
      });
    }
    for (const doc of docs) if (gone.includes(doc.key)) await ctx.db.delete("components", doc._id);
    return { removed: gone.length };
  },
});

/**
 * Shows a closed temporary panel again, from the history: the same panel
 * and what was in it, temporary again, with today's data in it.
 */
export const showAgainFromApp = mutation({
  args: { installToken: v.string(), id: v.id("shown") },
  handler: async (ctx, { installToken, id }): Promise<{ key: string } | null> => {
    const install = await findInstall(ctx, installToken);
    if (!install) return null;
    const owner = await ownerOf(ctx, install._id);
    const shown = await ctx.db.get("shown", id);
    if (!shown || shown.installId !== owner) return null;
    const docs = await loadDocs(ctx, install._id);
    const present = new Set(docs.map((doc) => doc.key));
    const panel = shown.components.find((c) => c.type === "panel");
    if (!panel) return null;
    // Still on screen from before: nothing to put back.
    if (present.has(panel.key)) return { key: panel.key };
    if (docs.length + shown.components.length > MAX_COMPONENTS) return null;
    for (const component of shown.components) {
      if (present.has(component.key)) continue;
      const marked = component.type === "panel" ? { ...component, shownFrom: id } : component;
      await ctx.db.insert("components", { installId: owner, ...marked });
    }
    return { key: panel.key };
  },
});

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
