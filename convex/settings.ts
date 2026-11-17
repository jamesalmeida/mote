import { ConvexError, v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { internalMutation, mutation, type MutationCtx, type QueryCtx } from "./_generated/server";
import { nextBatch, writeSetting } from "./changes";
import { findInstall, ownerOf } from "./identity";
import { CATALOG, DEFAULT_MODEL_SPEC } from "./models";
import { DEFAULT_VOICE, VOICE_OPTIONS } from "./voices";
import { SETTING_KINDS, type SettingKindName } from "./vocabulary";

export type SettingKind = SettingKindName;
/** A switch position, some text (a choice's value, or a date as ISO 8601), or a number. */
export type SettingValue = string | boolean | number;

/** A setting as the app and the model see it: definition and current value together. */
export type SettingView = {
  key: string;
  label: string;
  kind: SettingKind;
  value: SettingValue;
  /** For `choice`: the allowed values and how to show each. */
  options?: { value: string; label: string }[];
  /** For `number`: the range and the step a stepper or slider moves by. */
  min?: number;
  max?: number;
  step?: number;
  /** True for settings the person asked Mote to add; false for built-ins. */
  custom: boolean;
};

type Definition = Omit<SettingView, "value" | "custom"> & { default: SettingValue };

/**
 * Settings every Mote has from the first launch, with no UI until the person
 * asks for some. The app reads `appearance`, `handsFree`, `speakReplies`,
 * `statusText`, `captions` and (to choose between the server's voice and the phone's)
 * `voice` directly; the server reads `model`, `voice` and `assistantName`.
 */
export const BUILTIN_SETTINGS: Definition[] = [
  {
    key: "model",
    label: "AI model",
    kind: "choice",
    options: CATALOG.map((m) => ({ value: m.spec, label: `${m.name} (${m.maker})` })),
    default: DEFAULT_MODEL_SPEC,
  },
  {
    key: "appearance",
    label: "Appearance",
    kind: "choice",
    options: [
      { value: "system", label: "Match the device" },
      { value: "light", label: "Light" },
      { value: "dark", label: "Dark" },
    ],
    default: "system",
  },
  { key: "handsFree", label: "Keep listening after each answer", kind: "toggle", default: true },
  // Off, nothing from the microphone reaches Mote, in a conversation or on a
  // call, without ending either (issue #14).
  { key: "microphone", label: "Mote can hear you", kind: "toggle", default: true },
  { key: "speakReplies", label: "Speak answers out loud", kind: "toggle", default: true },
  { key: "voice", label: "Voice", kind: "choice", options: VOICE_OPTIONS, default: DEFAULT_VOICE },
  { key: "statusText", label: "Show what Mote is doing under the orb", kind: "toggle", default: true },
  { key: "captions", label: "Show Mote's words under the orb", kind: "toggle", default: true },
  { key: "assistantName", label: "Name", kind: "text", default: "" },
  {
    // Whether Jev chooses which tools and instructions a turn gets. Here to be
    // compared, not kept: see `route.ts` and `route:report`.
    key: "toolRouting",
    label: "How Mote picks its tools",
    kind: "choice",
    options: [
      { value: "all", label: "Every tool, every time" },
      { value: "jev", label: "Jev picks" },
    ],
    default: "all",
  },
  {
    // How a spoken conversation works: the usual way (any model), or a live
    // speech-to-speech call with OpenAI or Grok (`realtime.ts`, issue #10).
    key: "voiceMode",
    label: "Voice conversations",
    kind: "choice",
    options: [
      { value: "standard", label: "Standard (your AI model)" },
      { value: "openai", label: "Live call: OpenAI" },
      { value: "grok", label: "Live call: Grok" },
    ],
    default: "standard",
  },
];

export const MAX_CUSTOM_SETTINGS = 30;
const KEY_PATTERN = /^[a-z][a-zA-Z0-9_]{0,39}$/;

/** Every setting for an install: built-ins (with stored or default values) then custom ones. */
export async function loadSettings(ctx: QueryCtx | MutationCtx, installId: Id<"installs"> | null): Promise<SettingView[]> {
  // Settings belong to the person: a device that has joined another uses that one's rows.
  const owner = installId ? await ownerOf(ctx, installId) : null;
  const rows = owner
    ? await ctx.db
        .query("settings")
        .withIndex("by_installId_and_key", (q) => q.eq("installId", owner))
        .take(BUILTIN_SETTINGS.length + MAX_CUSTOM_SETTINGS)
    : [];
  const stored = new Map(rows.map((row) => [row.key, row]));

  const builtins: SettingView[] = BUILTIN_SETTINGS.map(({ default: fallback, ...definition }) => ({
    ...definition,
    value: stored.get(definition.key)?.value ?? fallback,
    custom: false,
  }));
  const customs: SettingView[] = rows
    .filter((row) => row.custom)
    .map((row) => ({
      key: row.key,
      label: row.custom!.label,
      kind: row.custom!.kind,
      value: row.value,
      options: row.custom!.options?.map((option) => ({ value: option, label: option })),
      ...numberRange(row.custom!),
      custom: true,
    }));
  return [...builtins, ...customs];
}

/** A number setting's range, filled in where the definition leaves it out. Pure. */
export function numberRange(definition: { kind: SettingKind; min?: number; max?: number; step?: number }) {
  if (definition.kind !== "number") return {};
  const min = definition.min ?? 0;
  const max = definition.max ?? Math.max(min + 1, 100);
  return { min, max, step: definition.step ?? (max - min > 100 ? 10 : 1) };
}

/**
 * Check a proposed value against a setting's kind. Tools pass strings, so
 * "true"/"on"/"yes" are accepted for toggles and choice labels for choices.
 */
export function coerceValue(
  setting: Pick<SettingView, "kind" | "options" | "label" | "min" | "max">,
  raw: SettingValue,
): { ok: true; value: SettingValue } | { ok: false; error: string } {
  switch (setting.kind) {
    case "number": {
      const number = typeof raw === "number" ? raw : Number(String(raw).trim());
      if (typeof raw === "boolean" || !Number.isFinite(number)) return { ok: false, error: `"${setting.label}" is a number; "${raw}" isn't one.` };
      const low = setting.min ?? -Infinity;
      const high = setting.max ?? Infinity;
      if (number < low || number > high) return { ok: false, error: `"${setting.label}" goes from ${low} to ${high}.` };
      return { ok: true, value: number };
    }
    case "date": {
      const text = String(raw).trim();
      if (typeof raw === "boolean" || Number.isNaN(Date.parse(text))) {
        return { ok: false, error: `"${setting.label}" is a date or time, as ISO 8601 with the person's offset; "${raw}" isn't one.` };
      }
      return { ok: true, value: text };
    }
    case "toggle": {
      if (typeof raw === "boolean") return { ok: true, value: raw };
      const word = String(raw).trim().toLowerCase();
      if (["true", "on", "yes", "1"].includes(word)) return { ok: true, value: true };
      if (["false", "off", "no", "0"].includes(word)) return { ok: true, value: false };
      return { ok: false, error: `"${setting.label}" is on or off; "${raw}" is neither.` };
    }
    case "choice": {
      const wanted = String(raw).trim().toLowerCase();
      const match = setting.options?.find(
        (option) => option.value.toLowerCase() === wanted || option.label.toLowerCase() === wanted,
      );
      if (match) return { ok: true, value: match.value };
      const allowed = (setting.options ?? []).map((option) => option.value).join(", ");
      return { ok: false, error: `"${raw}" is not an option for "${setting.label}". Options: ${allowed}.` };
    }
    case "text": {
      const text = String(raw).trim();
      if (text.length > 200) return { ok: false, error: "That value is too long (200 characters at most)." };
      return { ok: true, value: text };
    }
  }
}

type Outcome = { ok: true; setting: SettingView } | { ok: false; error: string };

async function writeValue(
  ctx: MutationCtx,
  installId: Id<"installs">,
  batch: number,
  key: string,
  raw: SettingValue,
): Promise<Outcome> {
  const setting = (await loadSettings(ctx, installId)).find((s) => s.key === key);
  if (!setting) return { ok: false, error: `There is no setting called "${key}".` };
  const coerced = coerceValue(setting, raw);
  if (!coerced.ok) return coerced;

  const owner = await ownerOf(ctx, installId);
  const row = await ctx.db
    .query("settings")
    .withIndex("by_installId_and_key", (q) => q.eq("installId", owner).eq("key", key))
    .unique();
  await writeSetting(ctx, installId, batch, key, { value: coerced.value, custom: row?.custom });
  return { ok: true, setting: { ...setting, value: coerced.value } };
}

/** Change a setting's value (model tool). Returns an explanation instead of throwing, so the model can recover. */
export const setValue = internalMutation({
  args: { installId: v.id("installs"), batch: v.number(), key: v.string(), value: v.union(v.string(), v.boolean(), v.number()) },
  handler: async (ctx, args): Promise<Outcome> => writeValue(ctx, args.installId, args.batch, args.key, args.value),
});

/** Add a setting the person asked for, or redefine one they added earlier. */
export const addCustom = internalMutation({
  args: {
    installId: v.id("installs"),
    batch: v.number(),
    key: v.string(),
    label: v.string(),
    kind: v.union(...SETTING_KINDS.map((kind) => v.literal(kind))),
    options: v.optional(v.array(v.string())),
    min: v.optional(v.number()),
    max: v.optional(v.number()),
    step: v.optional(v.number()),
    value: v.optional(v.union(v.string(), v.boolean(), v.number())),
  },
  handler: async (ctx, args): Promise<Outcome> => {
    if (!KEY_PATTERN.test(args.key)) {
      return { ok: false, error: "Setting keys start with a lowercase letter and use only letters, digits and underscores." };
    }
    if (BUILTIN_SETTINGS.some((s) => s.key === args.key)) {
      return { ok: false, error: `"${args.key}" is a built-in setting. Change its value with set_setting instead.` };
    }
    const label = args.label.trim().slice(0, 80);
    if (!label) return { ok: false, error: "A setting needs a label." };

    const options = args.kind === "choice" ? [...new Set((args.options ?? []).map((o) => o.trim()).filter(Boolean))] : undefined;
    if (args.kind === "choice" && (!options || options.length < 2)) {
      return { ok: false, error: "A choice setting needs at least two options." };
    }
    if (options && options.length > 12) return { ok: false, error: "A choice setting can have at most 12 options." };

    if (args.kind === "number" && args.min !== undefined && args.max !== undefined && args.min >= args.max) {
      return { ok: false, error: "A number setting's min must be below its max." };
    }
    const range = numberRange({ kind: args.kind, min: args.min, max: args.max, step: args.step });
    const definition = { label, kind: args.kind, options, ...range };
    const fallback: SettingValue =
      args.kind === "toggle" ? false : args.kind === "choice" ? options![0] : args.kind === "number" ? range.min! : args.kind === "date" ? new Date().toISOString() : "";
    const coerced = coerceValue(
      { ...definition, options: options?.map((o) => ({ value: o, label: o })) },
      args.value ?? fallback,
    );
    if (!coerced.ok) return coerced;

    const owner = await ownerOf(ctx, args.installId);
    const rows = await ctx.db
      .query("settings")
      .withIndex("by_installId_and_key", (q) => q.eq("installId", owner))
      .take(BUILTIN_SETTINGS.length + MAX_CUSTOM_SETTINGS);
    const existing = rows.find((row) => row.key === args.key);
    if (!existing && rows.filter((row) => row.custom).length >= MAX_CUSTOM_SETTINGS) {
      return { ok: false, error: `There are already ${MAX_CUSTOM_SETTINGS} added settings; remove one first.` };
    }
    await writeSetting(ctx, args.installId, args.batch, args.key, { value: coerced.value, custom: definition });

    return {
      ok: true,
      setting: {
        key: args.key,
        label,
        kind: args.kind,
        value: coerced.value,
        options: options?.map((o) => ({ value: o, label: o })),
        ...range,
        custom: true,
      },
    };
  },
});

/** Remove a setting the person added. Built-ins can't be removed. */
export const removeCustom = internalMutation({
  args: { installId: v.id("installs"), batch: v.number(), key: v.string() },
  handler: async (ctx, args): Promise<{ ok: true } | { ok: false; error: string }> => {
    if (BUILTIN_SETTINGS.some((s) => s.key === args.key)) {
      return { ok: false, error: `"${args.key}" is built in and can't be removed.` };
    }
    const owner = await ownerOf(ctx, args.installId);
    const row = await ctx.db
      .query("settings")
      .withIndex("by_installId_and_key", (q) => q.eq("installId", owner).eq("key", args.key))
      .unique();
    if (!row) return { ok: false, error: `There is no added setting called "${args.key}".` };
    await writeSetting(ctx, args.installId, args.batch, args.key, null);
    return { ok: true };
  },
});

/** The person changed a setting with a control on screen. */
export const setFromApp = mutation({
  args: { installToken: v.string(), key: v.string(), value: v.union(v.string(), v.boolean(), v.number()) },
  handler: async (ctx, args): Promise<null> => {
    const install = await findInstall(ctx, args.installToken);
    if (!install) throw new ConvexError({ code: "no_install", message: "Talk to Mote once before changing settings." });
    const outcome = await writeValue(ctx, install._id, await nextBatch(ctx, install._id), args.key, args.value);
    if (!outcome.ok) throw new ConvexError({ code: "bad_setting", message: outcome.error });
    return null;
  },
});
