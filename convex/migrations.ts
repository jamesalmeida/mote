import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { internalMutation, internalQuery } from "./_generated/server";
import type { Component } from "./layout";
import { BUILTIN_SETTINGS } from "./settings";

/**
 * One-time conversion of stored screens from the first vocabulary (six fixed
 * types, a source and an action per feature) to the general parts in
 * `vocabulary.ts`. See issue #3.
 *
 * Deploy with `schemaValidation: false` in `schema.ts`, run
 * `npx convex run migrations:convertScreens`, then deploy again with
 * validation back on. The undo log is cleared, since its snapshots are in the
 * old shape. Delete this file once every deployment has been converted.
 */

/** A component as the first vocabulary stored it. */
type Legacy = {
  key: string;
  type: string;
  slot?: string;
  parent?: string;
  order: number;
  label?: string;
  icon?: string;
  text?: string;
  source?: string;
  style?: string;
  attach?: boolean;
  settingKey?: string;
  action?: { kind: string; panel?: string; text?: string; key?: string; value?: string | boolean; from?: string };
};

const SOURCES: Record<string, string> = {
  "chat.history": "chat",
  "settings.all": "settings",
  "models.available": "models",
  "calendar.today": "calendar",
  "calendar.upcoming": "calendar",
  "reminders.open": "reminders",
  "alarms.all": "alarms",
  "memories.all": "memories",
};

const CONTROLS: Record<string, Component["type"]> = { toggle: "toggle", choice: "picker", text: "textField" };

function action(old: NonNullable<Legacy["action"]>): Component["action"] | null {
  switch (old.kind) {
    case "openPanel":
      return old.panel ? { kind: "open", panel: old.panel } : null;
    case "closePanel":
      return { kind: "close" };
    case "sendMessage":
      return old.text ? { kind: "say", text: old.text } : null;
    case "setSetting":
      return old.key && old.value !== undefined ? { kind: "set", key: old.key, value: old.value } : null;
    case "sendImage": {
      const args: Record<string, string> = {};
      if (old.text) args.text = old.text;
      if (old.from) args.from = old.from;
      return { kind: "run", command: "photo.send", ...(Object.keys(args).length ? { args } : {}) };
    }
    case "startListening":
      return { kind: "run", command: "listen" };
    case "shareScreen":
      return { kind: "run", command: "screen.share" };
    case "exportChat":
      return { kind: "share", source: "chat" };
    default:
      return null;
  }
}

/**
 * The same screen in the new shape. A setting control becomes the control for
 * its kind; a button beside the conversation in a panel moves to the panel's
 * top bar, where the old renderer drew it. Whatever can't be converted is
 * dropped, and named. Pure.
 */
export function convertScreen(rows: Legacy[], settingKinds: Record<string, string>): { components: Component[]; dropped: string[] } {
  const components: Component[] = [];
  const dropped: string[] = [];
  const chatPanels = new Set(rows.filter((row) => row.type === "list" && row.source === "chat.history" && row.parent).map((row) => row.parent!));
  for (const row of rows) {
    const base = {
      key: row.key,
      order: row.order,
      ...(row.slot ? { slot: row.slot as Component["slot"] } : {}),
      ...(row.parent ? { parent: row.parent } : {}),
    };
    switch (row.type) {
      case "panel":
        components.push({
          key: row.key,
          type: "panel",
          order: row.order,
          text: row.text ?? row.label ?? row.key,
          ...(row.style && row.style !== "sheet" ? { look: row.style } : {}),
        });
        break;
      case "list": {
        const source = row.source ? SOURCES[row.source] : undefined;
        if (!source) dropped.push(row.key);
        else components.push({ ...base, type: "list", source, ...(row.source === "calendar.upcoming" ? { range: { days: 7 } } : {}) });
        break;
      }
      case "text":
        components.push({ ...base, type: "text", text: row.text ?? "" });
        break;
      case "textInput":
        components.push({ ...base, type: "composer", ...(row.text ? { text: row.text } : {}), ...(row.attach ? { attach: true } : {}) });
        break;
      case "setting": {
        const type = row.settingKey ? CONTROLS[settingKinds[row.settingKey] ?? ""] : undefined;
        if (!type || !row.settingKey) dropped.push(row.key);
        else components.push({ ...base, type, bind: row.settingKey });
        break;
      }
      case "button": {
        const converted = row.action ? action(row.action) : null;
        if (!converted) {
          dropped.push(row.key);
          break;
        }
        components.push({
          ...base,
          type: "button",
          ...(row.parent && chatPanels.has(row.parent) ? { placement: "toolbar" as const } : {}),
          ...(row.label ? { label: row.label } : {}),
          ...(row.icon ? { icon: row.icon } : {}),
          action: converted,
        });
        break;
      }
      default:
        dropped.push(row.key);
    }
  }
  return { components, dropped };
}

export const convertScreens = internalMutation({
  args: {},
  handler: async (ctx): Promise<{ installs: number; components: number; dropped: string[]; undoRowsCleared: number }> => {
    const rows = (await ctx.db.query("components").take(4_000)) as unknown as (Legacy & { _id: Id<"components">; installId: Id<"installs"> })[];
    const byInstall = new Map<Id<"installs">, typeof rows>();
    for (const row of rows) byInstall.set(row.installId, [...(byInstall.get(row.installId) ?? []), row]);

    let converted = 0;
    const dropped: string[] = [];
    for (const [installId, mine] of byInstall) {
      const settingRows = await ctx.db
        .query("settings")
        .withIndex("by_installId_and_key", (q) => q.eq("installId", installId))
        .take(100);
      const kinds: Record<string, string> = Object.fromEntries(BUILTIN_SETTINGS.map((s) => [s.key, s.kind]));
      for (const row of settingRows) if (row.custom) kinds[row.key] = row.custom.kind;
      const { components, dropped: lost } = convertScreen(mine, kinds);
      for (const row of mine) await ctx.db.delete("components", row._id);
      for (const component of components) await ctx.db.insert("components", { installId, ...component });
      converted += components.length;
      dropped.push(...lost.map((key) => `${installId}:${key}`));
    }

    let cleared = 0;
    for (const change of await ctx.db.query("changes").take(4_000)) {
      await ctx.db.delete("changes", change._id);
      cleared++;
    }
    return { installs: byInstall.size, components: converted, dropped, undoRowsCleared: cleared };
  },
});

/** For checking a deployment before and after: every stored component's install, key and type. */
export const listScreens = internalQuery({
  args: { limit: v.optional(v.number()) },
  handler: async (ctx, { limit }) =>
    (await ctx.db.query("components").take(limit ?? 200)).map((row) => `${row.installId} ${row.key} ${row.type}`),
});

/**
 * Lists on the two fixed calendar sources become lists of the one ranged
 * `calendar` source (issues #11, #15): today, or seven days from today.
 * Run once per deployment: `npx convex run migrations:rangeCalendars`.
 */
export const rangeCalendars = internalMutation({
  args: {},
  handler: async (ctx): Promise<{ changed: number }> => {
    let changed = 0;
    for (const row of await ctx.db.query("components").take(4_000)) {
      if (row.type !== "list" || (row.source !== "calendar.today" && row.source !== "calendar.upcoming")) continue;
      await ctx.db.patch("components", row._id, {
        source: "calendar",
        ...(row.source === "calendar.upcoming" ? { range: { days: 7 } } : {}),
      });
      changed++;
    }
    return { changed };
  },
});
