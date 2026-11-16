import type { Infer } from "convex/values";
import { v } from "convex/values";
import { componentFields } from "./schema";
import { coerceValue, type SettingView } from "./settings";

/**
 * The rules of the component vocabulary, kept free of database access so they
 * can be tested directly. The model proposes a component; `buildComponent`
 * either returns the exact row to store or a sentence explaining what is
 * wrong, which goes back to the model so it can fix its request.
 */

const componentObject = v.object(componentFields);
export type Component = Infer<typeof componentObject>;

export const SLOTS = [
  "topLeading",
  "top",
  "topTrailing",
  "leading",
  "trailing",
  "bottomLeading",
  "bottom",
  "bottomTrailing",
] as const;
export const TYPES = ["button", "panel", "list", "text", "textInput", "setting"] as const;
export const SOURCES = [
  "chat.history",
  "settings.all",
  "models.available",
  "calendar.today",
  "calendar.upcoming",
  "reminders.open",
  "alarms.all",
  "memories.all",
] as const;
/** How a panel appears: up from the bottom, or in from the left or right edge like a menu. */
export const PANEL_STYLES = ["sheet", "drawerLeading", "drawerTrailing"] as const;
export const ACTION_KINDS = [
  "openPanel",
  "closePanel",
  "sendMessage",
  "sendImage",
  "setSetting",
  "startListening",
  "shareScreen",
  "exportChat",
] as const;

export const MAX_COMPONENTS = 40;
const KEY_PATTERN = /^[a-z][a-z0-9_]{0,39}$/;
const ICON_PATTERN = /^[a-z0-9]+(\.[a-z0-9]+)*$/;

/** What a tool call supplies: everything optional and loosely typed, because models send "" and omit freely. */
export type ComponentInput = {
  key: string;
  type: string;
  slot?: string;
  parent?: string;
  order?: number;
  label?: string;
  icon?: string;
  text?: string;
  source?: string;
  style?: string;
  settingKey?: string;
  attach?: boolean;
  action?: { kind: string; panel?: string; text?: string; key?: string; value?: string | boolean; from?: string };
};

type Built = { ok: true; component: Component } | { ok: false; error: string };

const clean = (value: string | undefined, max: number): string | undefined => {
  const trimmed = value?.trim();
  return trimmed ? trimmed.slice(0, max) : undefined;
};

const oneOf = <T extends string>(allowed: readonly T[], value: string | undefined): T | undefined =>
  allowed.find((candidate) => candidate === value);

export function buildComponent(input: ComponentInput, existing: Component[], settings: SettingView[]): Built {
  const key = input.key?.trim() ?? "";
  if (!KEY_PATTERN.test(key)) {
    return { ok: false, error: "key must start with a lowercase letter and use only lowercase letters, digits and underscores (40 at most)." };
  }
  const type = oneOf(TYPES, input.type);
  if (!type) return { ok: false, error: `type must be one of: ${TYPES.join(", ")}.` };

  const previous = existing.find((c) => c.key === key);
  if (previous && previous.type !== type) {
    return { ok: false, error: `"${key}" already exists as a ${previous.type}. Remove it first, or pick a different key.` };
  }
  if (!previous && existing.length >= MAX_COMPONENTS) {
    return { ok: false, error: `The screen already holds ${MAX_COMPONENTS} components; remove something first.` };
  }

  const label = clean(input.label, 60);
  const text = clean(input.text, 500);
  const icon = clean(input.icon, 60);
  if (icon && !ICON_PATTERN.test(icon)) {
    return { ok: false, error: `"${icon}" is not an SF Symbol name (they look like "line.3.horizontal" or "gearshape").` };
  }

  // Placement. Panels float above the canvas and are opened by a button.
  let slot = oneOf(SLOTS, clean(input.slot, 40));
  let parent = clean(input.parent, 40);
  if (clean(input.slot, 40) && !slot) return { ok: false, error: `slot must be one of: ${SLOTS.join(", ")}.` };
  if (type === "panel") {
    slot = undefined;
    parent = undefined;
  } else {
    if (slot && parent) return { ok: false, error: "Give either slot (on the canvas) or parent (inside a panel), not both." };
    if (!slot && !parent && type === "textInput") slot = "bottom";
    if (!slot && !parent) {
      return { ok: false, error: `Say where "${key}" goes: a slot on the canvas, or the parent panel it sits inside.` };
    }
    if (parent) {
      const panel = existing.find((c) => c.key === parent);
      if (!panel || panel.type !== "panel") {
        return { ok: false, error: `There is no panel called "${parent}". Create the panel first, then put things in it.` };
      }
    }
    if (type === "list" && !parent) return { ok: false, error: "A list lives inside a panel. Create a panel and set it as the list's parent." };
  }

  const component: Component = { key, type, slot, parent, order: 0, label, icon };

  switch (type) {
    case "button": {
      if (!label && !icon) return { ok: false, error: "A button needs an icon, a label, or both." };
      const action = buildAction(input.action, existing, settings);
      if (!action.ok) return action;
      component.action = action.action;
      break;
    }
    case "panel": {
      if (!text && !label) return { ok: false, error: "A panel needs a title; put it in text." };
      component.text = text ?? label;
      component.label = undefined;
      const wanted = clean(input.style, 40);
      const style = oneOf(PANEL_STYLES, wanted);
      if (wanted && !style) return { ok: false, error: `style must be one of: ${PANEL_STYLES.join(", ")}.` };
      // Changing a panel's title shouldn't quietly turn a drawer back into a sheet.
      const chosen = style ?? previous?.style;
      component.style = chosen === "sheet" ? undefined : chosen;
      break;
    }
    case "list": {
      const source = oneOf(SOURCES, clean(input.source, 40));
      if (!source) return { ok: false, error: `A list needs a source. One of: ${SOURCES.join(", ")}.` };
      component.source = source;
      break;
    }
    case "text":
      if (!text) return { ok: false, error: "A text component needs its words in text." };
      component.text = text;
      break;
    case "textInput":
      component.text = text;
      // Left out, it stays as it was: retitling a field shouldn't take its photo button away.
      component.attach = (input.attach ?? previous?.attach) === true ? true : undefined;
      break;
    case "setting": {
      const settingKey = clean(input.settingKey, 40);
      if (!settingKey || !settings.some((s) => s.key === settingKey)) {
        return { ok: false, error: `settingKey must name an existing setting: ${settings.map((s) => s.key).join(", ")}.` };
      }
      component.settingKey = settingKey;
      break;
    }
  }

  const siblings = existing.filter((c) => c.key !== key && c.slot === slot && c.parent === parent && c.type !== "panel");
  component.order =
    typeof input.order === "number" && Number.isFinite(input.order)
      ? input.order
      : previous && previous.slot === slot && previous.parent === parent
        ? previous.order
        : Math.max(-1, ...siblings.map((c) => c.order)) + 1;

  return { ok: true, component: stripUndefined(component) };
}

function buildAction(
  input: ComponentInput["action"],
  existing: Component[],
  settings: SettingView[],
): { ok: true; action: NonNullable<Component["action"]> } | { ok: false; error: string } {
  const kind = oneOf(ACTION_KINDS, input?.kind);
  if (!input || !kind) {
    return { ok: false, error: `A button needs an action. action.kind is one of: ${ACTION_KINDS.join(", ")}.` };
  }
  switch (kind) {
    case "openPanel": {
      const panel = clean(input.panel, 40);
      const target = existing.find((c) => c.key === panel);
      if (!target || target.type !== "panel") {
        return { ok: false, error: `openPanel needs action.panel to be an existing panel's key. Create the panel first.` };
      }
      return { ok: true, action: { kind, panel: target.key } };
    }
    case "sendMessage": {
      const text = clean(input.text, 500);
      if (!text) return { ok: false, error: "sendMessage needs action.text: what the button says to Mote when tapped." };
      return { ok: true, action: { kind, text } };
    }
    case "sendImage": {
      const text = clean(input.text, 500);
      const from = oneOf(["camera", "library"] as const, clean(input.from, 20));
      return { ok: true, action: { kind, ...(text ? { text } : {}), ...(from ? { from } : {}) } };
    }
    case "setSetting": {
      const setting = settings.find((s) => s.key === clean(input.key, 40));
      if (!setting) return { ok: false, error: `setSetting needs action.key to be an existing setting: ${settings.map((s) => s.key).join(", ")}.` };
      if (input.value === undefined) return { ok: false, error: "setSetting needs action.value." };
      const coerced = coerceValue(setting, input.value);
      if (!coerced.ok) return coerced;
      return { ok: true, action: { kind, key: setting.key, value: coerced.value } };
    }
    case "closePanel":
    case "startListening":
    case "shareScreen":
    case "exportChat":
      return { ok: true, action: { kind } };
  }
}

function stripUndefined<T extends object>(value: T): T {
  return Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined)) as T;
}

/** Everything that goes when `key` is removed: the component and, for a panel, what's inside it. */
export function removalSet(key: string, existing: Component[]): string[] {
  const target = existing.find((c) => c.key === key);
  if (!target) return [];
  const inside = target.type === "panel" ? existing.filter((c) => c.parent === key).map((c) => c.key) : [];
  return [key, ...inside];
}

/** Buttons that would be left pointing at a removed panel. */
export function danglingButtons(removed: string[], existing: Component[]): string[] {
  return existing
    .filter((c) => !removed.includes(c.key) && c.action?.kind === "openPanel" && removed.includes(c.action.panel))
    .map((c) => c.key);
}

/** Canvas order: by slot, then by `order`; children follow their panel. */
export function sortComponents<T extends Component>(components: T[]): T[] {
  return [...components].sort((a, b) => a.order - b.order || a.key.localeCompare(b.key));
}
