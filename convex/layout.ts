import type { Infer } from "convex/values";
import { v } from "convex/values";
import { componentFields } from "./schema";
import { coerceValue, type SettingView } from "./settings";
import {
  ACTION_KINDS,
  COMMANDS,
  EVERYTHING,
  FORMATS,
  LIST_LOOKS,
  MAX_DEPTH,
  PARTS,
  SLOTS,
  SOURCES,
  TOOLBAR_PARTS,
  commandSpec,
  partSpec,
  sourceSpec,
  type ActionShape,
  type Capability,
  type CommandName,
  type FieldType,
  type ListLook,
  type PartName,
  type SourceName,
} from "./vocabulary";

/**
 * The rules of the component vocabulary, kept free of database access so they
 * can be tested directly. What each part may hold comes from the registry in
 * `vocabulary.ts`. The model proposes a component; `buildComponent` either
 * returns the exact row to store or a sentence explaining what is wrong,
 * which goes back to the model so it can fix its request.
 */

const componentObject = v.object(componentFields);
export type Component = Infer<typeof componentObject>;
export type Action = NonNullable<Component["action"]>;

export const MAX_COMPONENTS = 40;
const MAX_ITEMS = 12;
const MAX_SWIPES = 3;
const KEY_PATTERN = /^[a-z][a-z0-9_]{0,39}$/;
const ICON_PATTERN = /^[a-z0-9]+(\.[a-z0-9]+)*$/;
const REFERENCE = /\{([a-zA-Z][a-zA-Z0-9]*)(?:\|([a-z]+))?\}/g;

/** What a tool call supplies: everything optional and loosely typed, because models send "" and omit freely. */
export type ActionInput = {
  kind?: string;
  panel?: string;
  text?: string;
  key?: string;
  value?: string | boolean | number;
  source?: string;
  command?: string;
  args?: Record<string, string | undefined>;
  confirm?: string;
};

export type ComponentInput = {
  key: string;
  type: string;
  slot?: string;
  parent?: string;
  placement?: string;
  wide?: { slot?: string; look?: string; hidden?: boolean };
  order?: number;
  label?: string;
  icon?: string;
  iconOff?: string;
  text?: string;
  footer?: string;
  look?: string;
  url?: string;
  bind?: string;
  value?: number;
  attach?: boolean;
  action?: ActionInput;
  items?: { label?: string; icon?: string; action?: ActionInput }[];
  source?: string;
  row?: { icon?: string; title?: string; subtitle?: string; detail?: string; checked?: string; toggle?: string; at?: string; until?: string; tint?: string };
  tap?: ActionInput;
  swipe?: { label?: string; icon?: string; destructive?: boolean; action?: ActionInput }[];
  range?: { from?: string; days?: number };
  temporary?: boolean;
};

type Outcome<T> = { ok: true; value: T } | { ok: false; error: string };
type Built = { ok: true; component: Component } | { ok: false; error: string };

const fail = (error: string) => ({ ok: false as const, error });

const clean = (value: string | undefined, max: number): string | undefined => {
  const trimmed = typeof value === "string" ? value.trim() : undefined;
  return trimmed ? trimmed.slice(0, max) : undefined;
};

const oneOf = <T extends string>(allowed: readonly T[], value: string | undefined): T | undefined =>
  allowed.find((candidate) => candidate === value);

const isPart = (name: string): name is PartName => name in PARTS;
const isSource = (name: string): name is SourceName => name in SOURCES;
const isCommand = (name: string): name is CommandName => name in COMMANDS;

const needsUpdate = (what: string) =>
  `The app on their device can't draw ${what} yet; it needs an app update. Say so rather than building something else.`;

/** What the rules need to know besides the proposal itself. */
export type Context = { existing: Component[]; settings: SettingView[]; can?: Capability };

export function buildComponent(input: ComponentInput, existing: Component[], settings: SettingView[], can: Capability = EVERYTHING): Built {
  const context: Context = { existing, settings, can };
  const key = input.key?.trim() ?? "";
  if (!KEY_PATTERN.test(key)) {
    return fail("key must start with a lowercase letter and use only lowercase letters, digits and underscores (40 at most).");
  }
  const type = input.type?.trim() ?? "";
  if (!isPart(type)) return fail(`type must be one of: ${Object.keys(PARTS).join(", ")}.`);
  if (!can.parts.includes(type)) return fail(needsUpdate(`a ${type}`));
  const spec = partSpec(type);

  const previous = existing.find((c) => c.key === key);
  if (previous && previous.type !== type) {
    return fail(`"${key}" already exists as a ${previous.type}. Remove it first, or pick a different key.`);
  }
  if (!previous && existing.length >= MAX_COMPONENTS) {
    return fail(`The screen already holds ${MAX_COMPONENTS} components; remove something first.`);
  }

  const placed = place(type, key, input, existing);
  if (!placed.ok) return placed;
  const { slot, parent, placement } = placed.value;
  const component: Component = { key, type, slot, parent, placement, order: 0 };

  const uses = (field: (typeof spec.fields)[number]) => (spec.fields as readonly string[]).includes(field);
  const label = clean(input.label, 60);
  const text = clean(input.text, 500);
  if (uses("label")) component.label = label;

  if (uses("icon")) {
    const icon = clean(input.icon, 60);
    if (icon && !ICON_PATTERN.test(icon)) return fail(`"${icon}" is not an SF Symbol name (they look like "line.3.horizontal" or "gearshape").`);
    component.icon = icon;
  }

  if (uses("iconOff")) {
    const iconOff = clean(input.iconOff, 60);
    if (iconOff && !ICON_PATTERN.test(iconOff)) return fail(`"${iconOff}" is not an SF Symbol name.`);
    component.iconOff = iconOff;
  }

  if (uses("look")) {
    const looks = spec.looks ?? [];
    const wanted = clean(input.look, 40);
    const look = oneOf(looks, wanted);
    if (wanted && !look) return fail(`A ${type}'s look is one of: ${looks.join(", ")}.`);
    // Left out, it stays as it was: retitling a drawer shouldn't turn it into a sheet.
    const chosen = look ?? (wanted === undefined ? previous?.look : undefined);
    component.look = chosen === looks[0] && type !== "list" ? undefined : chosen;
  }

  switch (type) {
    case "panel":
      if (!text && !label) return fail("A panel needs a title; put it in text.");
      component.text = text ?? label;
      component.temporary = input.temporary === true ? true : undefined;
      break;
    case "section":
      component.text = text ?? label;
      component.footer = clean(input.footer, 300);
      break;
    case "text":
      if (!text) return fail("A text needs its words in text.");
      component.text = text;
      break;
    case "image": {
      const url = clean(input.url, 500);
      if (url && !/^https:\/\/\S+$/.test(url)) return fail("An image's url must be an https address.");
      if (!url && !component.icon) return fail("An image needs an icon (an SF Symbol name) or a url.");
      component.url = url;
      break;
    }
    case "progress": {
      if (typeof input.value === "number" && Number.isFinite(input.value)) {
        component.value = Math.min(100, Math.max(0, input.value));
      } else {
        const bound = bindTo(input.bind, "number", settings, "A progress part needs a value from 0 to 100, or bind naming a number setting");
        if (!bound.ok) return bound;
        component.bind = bound.value;
      }
      break;
    }
    case "button": {
      if (!label && !component.icon) return fail("A button needs an icon, a label, or both.");
      const action = buildAction(input.action, context);
      if (!action.ok) return fail(`A button needs an action. ${action.error}`);
      component.action = action.value;
      break;
    }
    case "menu": {
      if (!label && !component.icon) return fail("A menu needs an icon, a label, or both.");
      const given = Array.isArray(input.items) ? input.items : [];
      if (given.length === 0) return fail("A menu needs items: each a label and an action.");
      if (given.length > MAX_ITEMS) return fail(`A menu holds at most ${MAX_ITEMS} items.`);
      const items: NonNullable<Component["items"]> = [];
      for (const item of given) {
        const itemLabel = clean(item.label, 60);
        if (!itemLabel) return fail("Every menu item needs a label.");
        const icon = clean(item.icon, 60);
        if (icon && !ICON_PATTERN.test(icon)) return fail(`"${icon}" is not an SF Symbol name.`);
        const action = buildAction(item.action, context);
        if (!action.ok) return fail(`Menu item "${itemLabel}": ${action.error}`);
        items.push(stripUndefined({ label: itemLabel, icon, action: action.value }));
      }
      component.items = items;
      break;
    }
    case "toggle":
    case "picker":
    case "slider":
    case "stepper":
    case "textField":
    case "datePicker": {
      const kind = (spec as { binds: Parameters<typeof bindTo>[1] }).binds;
      const bound = bindTo(input.bind, kind, settings, `A ${type} needs bind: the key of a ${kind} setting`);
      if (!bound.ok) return bound;
      component.bind = bound.value;
      if (type === "toggle" && component.look === "button" && !component.icon) {
        return fail("A toggle drawn as a button needs an icon (shown while on), and usually an iconOff (shown while off).");
      }
      // Symbols only mean something on a button.
      if (type === "toggle" && component.look !== "button") {
        component.icon = undefined;
        component.iconOff = undefined;
      }
      break;
    }
    case "list": {
      const built = buildList(input, previous, context, component.look);
      if (!built.ok) return built;
      Object.assign(component, built.value);
      break;
    }
    case "composer":
      component.text = text;
      // Left out, it stays as it was: retitling a field shouldn't take its photo button away.
      component.attach = (input.attach ?? previous?.attach) === true ? true : undefined;
      break;
    case "stack":
    case "divider":
    case "spacer":
      break;
  }

  if (input.wide && typeof input.wide === "object") {
    const wide = buildWide(input.wide, type, component);
    if (!wide.ok) return wide;
    component.wide = wide.value;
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

/** Where a part goes: a slot, a container, or (a panel) floating. */
function place(
  type: PartName,
  key: string,
  input: ComponentInput,
  existing: Component[],
): Outcome<{ slot?: Component["slot"]; parent?: string; placement?: "toolbar" }> {
  const spec = partSpec(type);
  if (spec.where === "floating") return { ok: true, value: {} };

  const wantedSlot = clean(input.slot, 40);
  let slot = oneOf(SLOTS, wantedSlot);
  if (wantedSlot && !slot) return fail(`slot must be one of: ${SLOTS.join(", ")}.`);
  const parent = clean(input.parent, 40);
  if (slot && parent) return fail("Give either slot (on the canvas) or parent (the container it sits in), not both.");
  if (!slot && !parent && type === "composer") slot = "bottom";
  const allowedIn = spec.where.in as readonly string[];
  if (!slot && !parent) {
    return fail(`Say where "${key}" goes: ${spec.where.slot ? "a slot on the canvas, or " : ""}the ${allowedIn.join(" or ")} it sits inside.`);
  }
  if (slot && !spec.where.slot) return fail(`A ${type} can't sit on the canvas; it goes inside a ${allowedIn.join(" or ")}.`);

  let placement: "toolbar" | undefined;
  if (parent) {
    const container = existing.find((c) => c.key === parent);
    if (!container || !partSpec(container.type).container) {
      return fail(`There is no container called "${parent}". Create the panel, section or stack first, then put things in it.`);
    }
    if (!allowedIn.includes(container.type)) return fail(`A ${type} goes inside a ${allowedIn.join(" or ")}, not a ${container.type}.`);
    if (parent === key || ancestors(parent, existing).includes(key)) return fail(`"${key}" can't sit inside itself.`);
    if (depthOf(parent, existing) + 1 > MAX_DEPTH) return fail(`That nests too deep; parts nest at most ${MAX_DEPTH} levels, counting the panel.`);
    if (clean(input.placement, 20) === "toolbar") {
      if (container.type !== "panel" || !TOOLBAR_PARTS.includes(type)) {
        return fail("Only a button or menu sitting directly in a panel can have placement toolbar.");
      }
      placement = "toolbar";
    }
  }
  return { ok: true, value: { slot, parent, placement } };
}

/** How a part changes on a screen wider than tall. Pure. */
function buildWide(input: NonNullable<ComponentInput["wide"]>, type: PartName, component: Component): Outcome<Component["wide"]> {
  const spec = partSpec(type);
  const wantedSlot = clean(input.slot, 40);
  const slot = oneOf(SLOTS, wantedSlot);
  if (wantedSlot && !slot) return fail(`wide.slot must be one of: ${SLOTS.join(", ")}.`);
  if (slot && !component.slot) return fail("wide.slot moves a part that sits in a slot; this one sits in a container.");
  const wantedLook = clean(input.look, 40);
  const looks = spec.looks ?? [];
  const look = oneOf(looks, wantedLook);
  if (wantedLook && !look) return fail(looks.length ? `A ${type}'s wide.look is one of: ${looks.join(", ")}.` : `A ${type} has no looks to change.`);
  const hidden = input.hidden === true ? true : undefined;
  if (!slot && !look && !hidden) return { ok: true, value: undefined };
  return { ok: true, value: stripUndefined({ slot, look, hidden }) };
}

/** The keys of the containers `key` sits inside, nearest first. */
function ancestors(key: string, existing: Component[]): string[] {
  const chain: string[] = [];
  let current = existing.find((c) => c.key === key);
  while (current?.parent && chain.length <= MAX_DEPTH + 1) {
    chain.push(current.parent);
    current = existing.find((c) => c.key === current!.parent);
  }
  return chain;
}

/** How deep `key` sits: a panel or something in a slot is 1. */
function depthOf(key: string, existing: Component[]): number {
  return ancestors(key, existing).length + 1;
}

function bindTo(raw: string | undefined, kind: SettingView["kind"], settings: SettingView[], need: string): Outcome<string> {
  const key = clean(raw, 40);
  const fitting = settings.filter((s) => s.kind === kind);
  const choices = fitting.length ? ` Settings of that kind: ${fitting.map((s) => s.key).join(", ")}.` : ` There are none yet; add one with add_setting first.`;
  if (!key) return fail(`${need}.${choices}`);
  const setting = settings.find((s) => s.key === key);
  if (!setting) return fail(`There is no setting called "${key}".${choices}`);
  if (setting.kind !== kind) return fail(`"${key}" is a ${setting.kind} setting; this needs a ${kind} one.${choices}`);
  return { ok: true, value: setting.key };
}

function buildList(
  input: ComponentInput,
  previous: Component | undefined,
  context: Context,
  chosenLook: string | undefined,
): Outcome<Partial<Component>> {
  const can = context.can ?? EVERYTHING;
  const name = clean(input.source, 40) ?? previous?.source;
  if (!name || !isSource(name)) return fail(`A list needs a source. One of: ${can.sources.join(", ")}.`);
  if (!can.sources.includes(name)) return fail(needsUpdate(`the ${name} list`));
  const source = sourceSpec(name);
  const fields = source.fields;

  const look = oneOf(Object.keys(LIST_LOOKS) as ListLook[], chosenLook);
  if (look) {
    const missing = LIST_LOOKS[look].needs.filter((field) => !(field in fields));
    if (missing.length) return fail(`The ${look} look needs ${missing.join(" and ")}, which ${name} doesn't have.`);
  }

  const out: Partial<Component> = { source: name, look: look && look !== source.look ? look : undefined };

  if (input.range && typeof input.range === "object") {
    if (!source.ranged) return fail(`The ${name} source doesn't take a range.`);
    const range = buildRange(input.range);
    if (!range.ok) return range;
    out.range = range.value;
  } else if (source.ranged) {
    // Without one: today, moving with the date.
    out.range = previous?.source === name ? previous.range : undefined;
  }

  if (input.row && typeof input.row === "object") {
    const row: NonNullable<Component["row"]> = {};
    for (const part of ["icon", "title", "subtitle", "detail", "checked", "toggle", "at", "until", "tint"] as const) {
      const value = clean(input.row[part], 200);
      if (!value) continue;
      const checked = checkTemplate(value, fields, `row.${part}`);
      if (!checked.ok) return checked;
      // A time on a timeline is one date field, nothing else.
      if (part === "at" || part === "until") {
        const field = /^\{([a-zA-Z][a-zA-Z0-9]*)\}$/.exec(value)?.[1];
        const dates = Object.keys(fields).filter((f) => fields[f] === "date");
        if (!field || fields[field] !== "date") return fail(`row.${part} is one date field, like {${dates[0] ?? "start"}}. Date fields here: ${dates.join(", ") || "none"}.`);
      }
      if (part === "tint" && !/^#[0-9a-fA-F]{6}$/.test(value) && !/^\{[a-zA-Z][a-zA-Z0-9]*\}$/.test(value)) {
        return fail("row.tint is a colour, #RRGGBB, or a field holding one like {color}.");
      }
      row[part] = value;
    }
    if (Object.keys(row).length) {
      if (!row.title) return fail("A row template needs a title, like {title}.");
      out.row = row;
    }
  }
  if (input.tap) {
    const tap = buildAction(input.tap, context, fields);
    if (!tap.ok) return fail(`tap: ${tap.error}`);
    out.tap = tap.value;
  }
  if (Array.isArray(input.swipe) && input.swipe.length) {
    if (input.swipe.length > MAX_SWIPES) return fail(`A row has at most ${MAX_SWIPES} swipe actions.`);
    const swipe: NonNullable<Component["swipe"]> = [];
    for (const item of input.swipe) {
      const label = clean(item.label, 30);
      if (!label) return fail("Every swipe action needs a label.");
      const icon = clean(item.icon, 60);
      if (icon && !ICON_PATTERN.test(icon)) return fail(`"${icon}" is not an SF Symbol name.`);
      const action = buildAction(item.action, context, fields);
      if (!action.ok) return fail(`Swipe "${label}": ${action.error}`);
      swipe.push(stripUndefined({ label, icon, destructive: item.destructive === true ? true : undefined, action: action.value }));
    }
    out.swipe = swipe;
  }
  return { ok: true, value: out };
}

/** A ranged source's days. `from` is a calendar date or absent (today). Pure. */
export function buildRange(input: { from?: string; days?: number }): Outcome<{ from?: string; days: number }> {
  const days = typeof input.days === "number" && Number.isFinite(input.days) ? Math.round(input.days) : 1;
  if (days < 1 || days > 62) return fail("range.days is from 1 to 62.");
  const from = clean(input.from, 20);
  if (from && !/^\d{4}-\d{2}-\d{2}$/.test(from)) return fail("range.from is a date written YYYY-MM-DD, or left out for today.");
  if (from && Number.isNaN(Date.parse(`${from}T00:00:00Z`))) return fail(`${from} isn't a date.`);
  return { ok: true, value: stripUndefined({ from, days }) };
}

/** `{field}` and `{field|format}` must name the source's fields and known formats. Pure. */
export function checkTemplate(text: string, fields: Record<string, FieldType> | undefined, where: string): Outcome<string> {
  for (const [, field, format] of text.matchAll(REFERENCE)) {
    if (!fields) return fail(`${where} uses {${field}}, but only a list's rows have fields to refer to.`);
    if (!(field in fields)) return fail(`${where} uses {${field}}, which isn't a field. Fields: ${Object.keys(fields).join(", ")}.`);
    if (format && !(format in FORMATS)) return fail(`${where} uses the format ${format}. Formats: ${Object.keys(FORMATS).join(", ")}.`);
  }
  return { ok: true, value: text };
}

const hasReference = (text: string) => new RegExp(REFERENCE.source).test(text);

export function buildAction(input: ActionInput | undefined, context: Context, fields?: Record<string, FieldType>): Outcome<Action> {
  const can = context.can ?? EVERYTHING;
  const kind = oneOf(ACTION_KINDS, input?.kind?.trim());
  if (!input || !kind) return fail(`action.kind is one of: ${ACTION_KINDS.join(", ")}.`);
  const template = (value: string | undefined, max: number, where: string): Outcome<string | undefined> => {
    const text = clean(value, max);
    if (!text) return { ok: true, value: undefined };
    const checked = checkTemplate(text, fields, where);
    return checked.ok ? { ok: true, value: text } : checked;
  };
  const confirm = clean(input.confirm, 160);
  const done = (action: Action): Outcome<Action> => ({ ok: true, value: stripUndefined({ ...action, confirm }) });

  switch (kind) {
    case "open": {
      const panel = clean(input.panel, 40);
      const target = context.existing.find((c) => c.key === panel);
      if (!target || target.type !== "panel") return fail("open needs action.panel to be an existing panel's key. Create the panel first.");
      return done({ kind, panel: target.key });
    }
    case "close":
      return done({ kind });
    case "say": {
      const text = template(input.text, 500, "action.text");
      if (!text.ok) return text;
      if (!text.value) return fail("say needs action.text: what it says to you when tapped.");
      return done({ kind, text: text.value });
    }
    case "set": {
      const setting = context.settings.find((s) => s.key === clean(input.key, 40));
      if (!setting) return fail(`set needs action.key to be an existing setting: ${context.settings.map((s) => s.key).join(", ")}.`);
      if (input.value === undefined || input.value === "") return fail("set needs action.value.");
      if (typeof input.value === "string" && hasReference(input.value)) {
        const checked = checkTemplate(input.value, fields, "action.value");
        if (!checked.ok) return checked;
        return done({ kind, key: setting.key, value: input.value });
      }
      const coerced = coerceValue(setting, input.value);
      if (!coerced.ok) return coerced;
      return done({ kind, key: setting.key, value: coerced.value });
    }
    case "share": {
      const source = clean(input.source, 40);
      if (source) {
        if (!isSource(source)) return fail(`share's source is one of: ${can.sources.join(", ")}.`);
        if (!can.sources.includes(source)) return fail(needsUpdate(`the ${source} list`));
        return done({ kind, source });
      }
      const text = template(input.text, 2_000, "action.text");
      if (!text.ok) return text;
      if (!text.value) return fail("share needs action.source (a list's source) or action.text.");
      return done({ kind, text: text.value });
    }
    case "run": {
      const command = clean(input.command, 40);
      if (!command || !isCommand(command)) return fail(`run needs action.command, one of: ${can.commands.join(", ")}.`);
      if (!can.commands.includes(command)) return fail(needsUpdate(`the ${command} command`));
      const spec = commandSpec(command);
      const given = input.args && typeof input.args === "object" ? input.args : {};
      const args: Record<string, string> = {};
      for (const [name, raw] of Object.entries(given)) {
        const value = clean(raw, 500);
        if (!value) continue;
        const about = spec.args[name];
        if (!about) {
          const known = Object.keys(spec.args);
          return fail(`${command} takes ${known.length ? `only ${known.join(", ")}` : "no args"}; "${name}" isn't one.`);
        }
        const checked = checkTemplate(value, fields, `args.${name}`);
        if (!checked.ok) return checked;
        if (about.oneOf && !hasReference(value) && !about.oneOf.includes(value)) return fail(`${command}'s ${name} is ${about.oneOf.join(" or ")}.`);
        args[name] = value;
      }
      for (const [name, about] of Object.entries(spec.args)) {
        if (about.required && !args[name]) return fail(`${command} needs args.${name}: ${about.doc}.`);
      }
      return done({ kind, command, args: Object.keys(args).length ? args : undefined });
    }
  }
}

function stripUndefined<T extends object>(value: T): T {
  return Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined)) as T;
}

/** Everything that goes when `key` is removed: the component and, for a container, everything inside it. */
export function removalSet(key: string, existing: Component[]): string[] {
  if (!existing.some((c) => c.key === key)) return [];
  const gone = [key];
  for (let i = 0; i < gone.length; i++) {
    for (const child of existing) if (child.parent === gone[i] && !gone.includes(child.key)) gone.push(child.key);
  }
  return gone;
}

/** Every action a component holds: its own, its menu items', its rows'. */
export function actionsOf(component: Component): ActionShape[] {
  return [
    ...(component.action ? [component.action] : []),
    ...(component.items ?? []).map((item) => item.action),
    ...(component.tap ? [component.tap] : []),
    ...(component.swipe ?? []).map((item) => item.action),
  ];
}

/** Parts that would be left with an action opening a removed panel. */
export function danglingButtons(removed: string[], existing: Component[]): string[] {
  return existing
    .filter((c) => !removed.includes(c.key) && actionsOf(c).some((a) => a.kind === "open" && a.panel && removed.includes(a.panel)))
    .map((c) => c.key);
}

/** Canvas order: by `order`, then key. */
export function sortComponents<T extends Component>(components: T[]): T[] {
  return [...components].sort((a, b) => a.order - b.order || a.key.localeCompare(b.key));
}

/**
 * A component as the app draws it: a list's look, row, tap and swipe filled
 * in from its source wherever the model left them out, so the app needs no
 * copy of the defaults. Pure.
 */
export function resolved(component: Component): Component {
  if (component.type !== "list" || !component.source || !isSource(component.source)) return component;
  const source = sourceSpec(component.source);
  const look = (component.look ?? source.look) as ListLook;
  const lookRow = (LIST_LOOKS[look] as { row?: Component["row"] } | undefined)?.row;
  return stripUndefined({
    ...component,
    look,
    // A look may draw rows its own way (a calendar has the day as its heading).
    row: component.row ?? lookRow ?? source.row,
    tap: component.tap ?? source.tap,
    swipe: component.swipe ?? (source.swipe as Component["swipe"]),
  });
}
