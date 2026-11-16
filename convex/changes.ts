import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { ownerOf } from "./identity";

/**
 * The undo log. Every write to `components` or `settings` goes through
 * `writeComponent` / `writeSetting`, which first record what was there, so
 * nothing a person changes by voice or by touch is ever unrecoverable.
 *
 * The screen, the settings and this log are the person's, not the device's:
 * every function here takes whichever device is asking and goes by `ownerOf`,
 * so "undo" on one device reverts the last change made on any of them.
 */

type ComponentRow = Omit<Doc<"components">, "_id" | "_creationTime" | "installId">;
type SettingRow = Pick<Doc<"settings">, "value" | "custom">;

/** One reverted change, in words the model can relay. */
export type Undone = { what: "component" | "setting"; key: string; now: string };

const stripComponent = ({ _id, _creationTime, installId, ...row }: Doc<"components">): ComponentRow => row;

async function findComponent(ctx: MutationCtx, installId: Id<"installs">, key: string) {
  return await ctx.db
    .query("components")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", installId).eq("key", key))
    .unique();
}

async function findSetting(ctx: MutationCtx, installId: Id<"installs">, key: string) {
  return await ctx.db
    .query("settings")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", installId).eq("key", key))
    .unique();
}

async function applyComponent(ctx: MutationCtx, installId: Id<"installs">, key: string, next: ComponentRow | null) {
  const current = await findComponent(ctx, installId, key);
  if (current && next) await ctx.db.replace("components", current._id, { installId, ...next });
  else if (current) await ctx.db.delete("components", current._id);
  else if (next) await ctx.db.insert("components", { installId, ...next });
  return current;
}

async function applySetting(ctx: MutationCtx, owner: Id<"installs">, key: string, next: SettingRow | null) {
  const current = await findSetting(ctx, owner, key);
  if (current && next) await ctx.db.replace("settings", current._id, { installId: owner, key, ...next });
  else if (current) await ctx.db.delete("settings", current._id);
  else if (next) await ctx.db.insert("settings", { installId: owner, key, ...next });
  return current;
}

/**
 * A batch number for a new request: later than every batch this install has.
 * Clock time alone isn't enough, since two taps (or a tap and a turn) can land
 * in the same millisecond and would then undo together.
 */
export async function nextBatch(ctx: MutationCtx, asking: Id<"installs">): Promise<number> {
  const installId = await ownerOf(ctx, asking);
  const latest = await ctx.db
    .query("changes")
    .withIndex("by_installId_and_batch", (q) => q.eq("installId", installId))
    .order("desc")
    .first();
  return Math.max(Date.now(), (latest?.batch ?? 0) + 1);
}

/** Store (or with `null`, delete) a component, logging its previous state under `batch`. */
export async function writeComponent(
  ctx: MutationCtx,
  asking: Id<"installs">,
  batch: number,
  key: string,
  next: ComponentRow | null,
) {
  const installId = await ownerOf(ctx, asking);
  const previous = await applyComponent(ctx, installId, key, next);
  await ctx.db.insert("changes", {
    installId,
    batch,
    target: "component",
    key,
    component: previous ? stripComponent(previous) : undefined,
  });
}

/** Store (or with `null`, delete) a setting row, logging its previous state under `batch`. */
export async function writeSetting(
  ctx: MutationCtx,
  asking: Id<"installs">,
  batch: number,
  key: string,
  next: SettingRow | null,
) {
  const installId = await ownerOf(ctx, asking);
  const previous = await applySetting(ctx, installId, key, next);
  await ctx.db.insert("changes", {
    installId,
    batch,
    target: "setting",
    key,
    setting: previous ? { value: previous.value, custom: previous.custom } : undefined,
  });
}

/** Revert the most recent batch. Returns what changed back, newest change first; empty if there was nothing to undo. */
export async function undoLatest(ctx: MutationCtx, asking: Id<"installs">): Promise<Undone[]> {
  const installId = await ownerOf(ctx, asking);
  const latest = await ctx.db
    .query("changes")
    .withIndex("by_installId_and_batch", (q) => q.eq("installId", installId))
    .order("desc")
    .first();
  if (!latest) return [];

  const entries = await ctx.db
    .query("changes")
    .withIndex("by_installId_and_batch", (q) => q.eq("installId", installId).eq("batch", latest.batch))
    .order("desc")
    .take(200);

  // Newest first, so a key touched twice in the batch ends at its original state.
  const undone = new Map<string, Undone>();
  for (const entry of entries) {
    if (entry.target === "component") {
      await applyComponent(ctx, installId, entry.key, entry.component ?? null);
      undone.set(`component:${entry.key}`, {
        what: "component",
        key: entry.key,
        now: entry.component ? "back as it was" : "removed",
      });
    } else {
      await applySetting(ctx, installId, entry.key, entry.setting ?? null);
      undone.set(`setting:${entry.key}`, {
        what: "setting",
        key: entry.key,
        now: entry.setting ? `back to ${JSON.stringify(entry.setting.value)}` : "back to its default, or removed if it was newly added",
      });
    }
    await ctx.db.delete("changes", entry._id);
  }
  return [...undone.values()];
}
