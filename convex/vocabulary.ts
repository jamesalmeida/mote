/**
 * Everything Mote can put on screen, as data. One registry, read by four
 * things that must agree: the rules (`layout.ts`), the `set_component` tool's
 * schema, the vocabulary part of the prompt (`describeVocabulary`), and the
 * check against what the installed app can draw (`Capability`).
 *
 * The app mirrors it with one renderer per part, one provider per source and
 * one handler per command. Adding one of those is an entry here, its
 * counterpart in the app, and a new app build. Every combination of parts
 * that already exist works without one.
 *
 * Kept free of Convex imports so the schema, the rules and the tests can all
 * read it.
 */

/** The fixed places around the orb. The center is the orb's. */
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
export type SlotName = (typeof SLOTS)[number];

/** Which fields a part reads. The rules refuse any field a part doesn't list. */
export type Field =
  | "label"
  | "icon"
  | "iconOff"
  | "text"
  | "footer"
  | "look"
  | "url"
  | "bind"
  | "value"
  | "attach"
  | "action"
  | "items"
  | "source"
  | "row"
  | "tap"
  | "swipe"
  | "range"
  | "temporary";

type PartSpec = {
  /** One line for the prompt. */
  doc: string;
  /** Holds other parts. */
  container?: boolean;
  /** Where it may go: on the canvas (a slot), in which containers, or floating (panels). */
  where: { slot: boolean; in: readonly string[] } | "floating";
  fields: readonly Field[];
  /** Ways it can be drawn; the first is the default. */
  looks?: readonly string[];
  /** For a control: the kind of setting it reads and writes. */
  binds?: SettingKindName;
};

export const SETTING_KINDS = ["toggle", "choice", "text", "number", "date"] as const;
export type SettingKindName = (typeof SETTING_KINDS)[number];

const ANYWHERE = { slot: true, in: ["panel", "section", "stack"] } as const;
const IN_PANELS = { slot: false, in: ["panel", "section"] } as const;

export const PARTS = {
  panel: {
    doc: "a surface that opens over the canvas, with its title in text. Reached through an open action; or, with temporary true, it opens by itself, needs no button, and is gone once they close it, for showing something just for this answer (their day, a week of their calendar). sheet slides up from the bottom; drawerLeading and drawerTrailing slide in from that side, for a menu or sidebar",
    container: true,
    where: "floating",
    fields: ["text", "look", "temporary"],
    looks: ["sheet", "drawerLeading", "drawerTrailing"],
  },
  section: {
    doc: "a titled group inside a panel, with an optional footer note",
    container: true,
    where: { slot: false, in: ["panel"] },
    fields: ["text", "footer"],
  },
  stack: {
    doc: "lines up the parts inside it, as a column (the default) or a row",
    container: true,
    where: ANYWHERE,
    fields: ["look"],
    looks: ["column", "row"],
  },
  text: {
    doc: "words, in a style",
    where: ANYWHERE,
    fields: ["text", "look"],
    looks: ["body", "title", "headline", "caption"],
  },
  image: {
    doc: "an SF Symbol (icon) or a picture from an https address (url), with label read to VoiceOver",
    where: ANYWHERE,
    fields: ["icon", "url", "label"],
  },
  progress: {
    doc: "how far along something is: a fixed value from 0 to 100, or bound to a number setting",
    where: ANYWHERE,
    fields: ["label", "value", "bind", "look"],
    looks: ["bar", "ring"],
  },
  divider: { doc: "a thin line between parts", where: ANYWHERE, fields: [] },
  spacer: { doc: "empty room that pushes neighbours apart in a stack", where: { slot: false, in: ["stack"] }, fields: [] },
  button: {
    doc: "an icon, a label, or both, that does one action when tapped",
    where: ANYWHERE,
    fields: ["label", "icon", "action"],
  },
  menu: {
    doc: "an icon or label that opens a short list of choices (items), each with its own action",
    where: ANYWHERE,
    fields: ["label", "icon", "items"],
  },
  toggle: {
    doc: "on or off: a switch, or with look button a round icon button that flips it, showing icon when on and iconOff when off (for mute, dark mode and the like)",
    where: ANYWHERE,
    fields: ["label", "bind", "look", "icon", "iconOff"],
    looks: ["switch", "button"],
    binds: "toggle",
  },
  picker: {
    doc: "a choice among a setting's options",
    where: ANYWHERE,
    fields: ["label", "bind", "look"],
    looks: ["menu", "segmented", "inline"],
    binds: "choice",
  },
  slider: { doc: "a number dragged between the setting's minimum and maximum", where: ANYWHERE, fields: ["label", "bind"], binds: "number" },
  stepper: { doc: "a number nudged up and down by the setting's step", where: ANYWHERE, fields: ["label", "bind"], binds: "number" },
  textField: { doc: "a short piece of text the person types", where: ANYWHERE, fields: ["label", "bind"], binds: "text" },
  datePicker: {
    doc: "a date, a time, or both",
    where: ANYWHERE,
    fields: ["label", "bind", "look"],
    looks: ["date", "time", "dateAndTime"],
    binds: "date",
  },
  list: {
    doc: "live rows from a source, drawn in a look; rows can do something when tapped (tap) or swiped (swipe)",
    where: IN_PANELS,
    fields: ["source", "look", "row", "tap", "swipe", "range"],
    looks: ["rows", "messages", "controls", "calendar", "timeline"],
  },
  composer: {
    doc: "a field for typing a message to you instead of speaking, placeholder in text; attach adds a button for photos",
    where: ANYWHERE,
    fields: ["text", "attach"],
  },
} as const satisfies Record<string, PartSpec>;

export type PartName = keyof typeof PARTS;
export const PART_NAMES = Object.keys(PARTS) as PartName[];

export const partSpec = (name: PartName): PartSpec => PARTS[name];

/** Parts that only make sense among a panel's top-bar buttons. */
export const TOOLBAR_PARTS: readonly PartName[] = ["button", "menu"];

/** How deep parts may nest, counting the panel. */
export const MAX_DEPTH = 4;

// ---------------------------------------------------------------------------
// Looks for a list: how its rows are drawn. A look is defined by the fields it
// needs, not by which source it shows, so any source with those fields can use it.

export const LIST_LOOKS = {
  rows: {
    doc: "one row per item from the row template: icon, title, subtitle, detail on the trailing side, checked for a checkmark, toggle for a switch showing a yes/no field (flipping it does the row's tap)",
    needs: [],
  },
  messages: {
    doc: "a conversation: who spoke, what they said, any pictures; opens at the latest",
    needs: ["speaker", "text"],
  },
  controls: { doc: "each row is the working control for one setting", needs: ["key", "kind", "value"] },
  timeline: {
    doc: "the rows on a timeline of the day, by time: each at row.at (default {start}) lasting until row.until (default {end}), as blocks against the hours; rows with no time, or all day, sit along the top; a line marks now. Any rows with a time can use it: give row.at the date field, like {due} for reminders or {firesAt} for timers and alarms. Over several days, a timeline per day",
    needs: [],
    row: { title: "{title}", subtitle: "{location}", detail: "{start|time} – {end|time}", at: "{start}", until: "{end}", tint: "{color}" },
  },
  calendar: {
    doc: "the rows on a calendar by their start: one day as a timeline, a few as an agenda grouped by day, longer as a month grid where tapping a day shows what is on it",
    needs: ["start"],
    // The day is the heading, so a row needn't say it again.
    row: { title: "{title}", subtitle: "{start|time} – {end|time}", tint: "{color}" },
  },
} as const satisfies Record<string, { doc: string; needs: readonly string[]; row?: RowTemplate }>;
export type ListLook = keyof typeof LIST_LOOKS;

// ---------------------------------------------------------------------------
// Sources: named collections a list can show, each with known fields.

export type FieldType = "text" | "number" | "bool" | "date" | "pictures";

export type RowTemplate = {
  icon?: string;
  title?: string;
  subtitle?: string;
  detail?: string;
  checked?: string;
  toggle?: string;
  /** A colour for the row, as #RRGGBB or a field holding one ({color}). */
  tint?: string;
  /** For a timeline: the date field a row starts at, and the one it lasts until. */
  at?: string;
  until?: string;
};

type SourceSpec = {
  doc: string;
  /** Takes a `range` of days. */
  ranged?: boolean;
  /** What the app calls it: a list's heading beside other things, a shared file's name. */
  title: string;
  /** What an empty list says. */
  empty: string;
  fields: Record<string, FieldType>;
  /** Where the rows come from. Phone data never passes through the server. */
  from: "server" | "phone" | "app";
  look: ListLook;
  row?: RowTemplate;
  tap?: ActionShape;
  swipe?: readonly { label: string; icon?: string; destructive?: boolean; action: ActionShape }[];
};

export const SOURCES = {
  chat: {
    title: "Conversation",
    empty: "Nothing said yet.",
    doc: "the conversation so far",
    fields: { id: "text", speaker: "text", text: "text", at: "date", images: "pictures" },
    from: "server",
    look: "messages",
  },
  memories: {
    title: "What Mote remembers",
    empty: "Nothing remembered yet. Tell Mote something about you and it will keep it.",
    doc: "what you remember about them",
    fields: { id: "text", text: "text", at: "date" },
    from: "server",
    look: "rows",
    row: { title: "{text}" },
    swipe: [{ label: "Forget", icon: "trash", destructive: true, action: { kind: "run", command: "memory.forget", args: { id: "{id}" } } }],
  },
  settings: {
    title: "Settings",
    empty: "No settings.",
    doc: "every setting, each with a working control",
    fields: { key: "text", label: "text", kind: "text", value: "text" },
    from: "app",
    look: "controls",
  },
  models: {
    title: "AI models",
    empty: "No models.",
    doc: "the AI models; tapping one switches to it",
    fields: { value: "text", label: "text", selected: "bool" },
    from: "app",
    look: "rows",
    row: { title: "{label}", checked: "{selected}" },
    tap: { kind: "set", key: "model", value: "{value}" },
  },
  calendar: {
    title: "Calendar",
    empty: "Nothing on your calendar then.",
    doc: "events from the phone's calendar over a range of days (range: from and days; leave from out for today, so it moves with the date)",
    fields: { id: "text", title: "text", start: "date", end: "date", allDay: "bool", location: "text", calendar: "text", color: "text" },
    from: "phone",
    look: "rows",
    row: { title: "{title}", subtitle: "{start|day} · {start|time} – {end|time}" },
    ranged: true,
  },
  reminders: {
    title: "Reminders",
    empty: "No reminders to do.",
    doc: "reminders not yet done; tapping one ticks it off",
    fields: { id: "text", title: "text", due: "date", list: "text" },
    from: "phone",
    look: "rows",
    row: { icon: "circle", title: "{title}", subtitle: "{due|when}" },
    tap: { kind: "run", command: "reminder.complete", args: { id: "{id}" } },
  },
  alarms: {
    title: "Timers and alarms",
    empty: "No timers or alarms.",
    doc: "timers counting down and alarms still to ring; swipe one to cancel it",
    fields: { id: "text", title: "text", kind: "text", icon: "text", firesAt: "date" },
    from: "app",
    look: "rows",
    row: { icon: "{icon}", title: "{title}", detail: "{firesAt|countdown}" },
    swipe: [{ label: "Cancel", destructive: true, action: { kind: "run", command: "alarm.cancel", args: { id: "{id}" } } }],
  },
  permissions: {
    title: "What Mote can use",
    empty: "Nothing to show.",
    doc: "the phone's data and features Mote can use (calendar, reminders, location, notifications, alarms, microphone, speech recognition, camera, Live Activities) and whether each is allowed; its switch asks for one not yet asked, and otherwise opens the Settings app, the only place iOS lets a permission be changed",
    fields: { id: "text", title: "text", status: "text", allowed: "bool", icon: "text" },
    from: "phone",
    look: "rows",
    row: { icon: "{icon}", title: "{title}", subtitle: "{status}", toggle: "{allowed}" },
    tap: { kind: "run", command: "permission.request", args: { id: "{id}" } },
  },
} as const satisfies Record<string, SourceSpec>;

export type SourceName = keyof typeof SOURCES;
export const SOURCE_NAMES = Object.keys(SOURCES) as SourceName[];
export const sourceSpec = (name: SourceName): SourceSpec => SOURCES[name];

/** Each source as the app needs it to draw a list or share one: its name, empty text, look and rows. */
export function sourcesForApp() {
  return Object.fromEntries(
    SOURCE_NAMES.map((name) => {
      const { title, empty, look, row } = sourceSpec(name);
      return [name, { title, empty, look, ...(row ? { row } : {}) }];
    }),
  );
}

/** How a `{field|format}` reference can be shown. */
export const FORMATS = {
  time: "the time of day, 3:30 PM",
  date: "the date, Nov 15",
  day: "the weekday and date, Saturday, November 15",
  when: "the day and time, Sat, Nov 15, 3:30 PM",
  countdown: "a live countdown to it",
} as const;
export type FormatName = keyof typeof FORMATS;

// ---------------------------------------------------------------------------
// Actions: what a button, a menu item or a row does.

export const ACTIONS = {
  open: { doc: "open a panel (panel: its key)" },
  close: { doc: "close the open panel" },
  say: { doc: "send words to you as if spoken (text), for shortcuts" },
  set: { doc: "set a setting (key) to a value" },
  share: { doc: "hand a source's rows (source) or some words (text) to the phone's share sheet, to save, copy or send" },
  run: { doc: "run a command (command) with its args" },
} as const;
export type ActionKind = keyof typeof ACTIONS;
export const ACTION_KINDS = Object.keys(ACTIONS) as ActionKind[];

/** An action as stored. Strings may hold `{field}` references when it belongs to a list's rows. */
export type ActionShape = {
  kind: ActionKind;
  panel?: string;
  text?: string;
  key?: string;
  value?: string | boolean | number;
  source?: string;
  command?: string;
  args?: Record<string, string>;
  /** Ask first, with these words, before doing it. */
  confirm?: string;
};

// Commands: named things the app can do that aren't drawn. `run` names one.

type CommandSpec = {
  doc: string;
  args: Record<string, { required?: boolean; oneOf?: readonly string[]; doc: string }>;
};

export const COMMANDS = {
  listen: { doc: "start listening, as tapping the orb does", args: {} },
  "screen.share": { doc: "start sharing their screen with you, or stop if it is being shared", args: {} },
  "photo.send": {
    doc: "they take or pick a photo and it is sent to you",
    args: {
      text: { doc: "words sent with the photo, like What is this?" },
      from: { oneOf: ["camera", "library"], doc: "always the camera, or always the library; leave out to offer both" },
    },
  },
  "memory.forget": { doc: "forget one memory", args: { id: { required: true, doc: "the memory's id" } } },
  "reminder.complete": { doc: "mark a reminder done", args: { id: { required: true, doc: "the reminder's id" } } },
  "alarm.cancel": { doc: "cancel a timer or alarm", args: { id: { required: true, doc: "its id" } } },
  "permission.request": {
    doc: "ask for one of the phone's permissions if it hasn't been asked yet, otherwise open Mote's page in the Settings app",
    args: { id: { required: true, doc: "the permission's id from the permissions source" } },
  },
} as const satisfies Record<string, CommandSpec>;

export type CommandName = keyof typeof COMMANDS;
export const COMMAND_NAMES = Object.keys(COMMANDS) as CommandName[];
export const commandSpec = (name: CommandName): CommandSpec => COMMANDS[name];

/** Every argument name any command takes, for the tool schema. */
export const COMMAND_ARGS = [...new Set(COMMAND_NAMES.flatMap((name) => Object.keys(COMMANDS[name].args)))];

// ---------------------------------------------------------------------------
// What the installed app can draw. Sent with every turn; the model is offered
// only what is in it, and the rules refuse anything else.

export type Capability = { parts: PartName[]; sources: SourceName[]; commands: CommandName[] };

export const EVERYTHING: Capability = { parts: PART_NAMES, sources: SOURCE_NAMES, commands: COMMAND_NAMES };

/** What an app says it can draw, keeping only names this server knows. Absent means everything (the CLI, tests). Pure. */
export function capabilityFrom(raw: unknown): Capability {
  if (typeof raw !== "object" || raw === null) return EVERYTHING;
  const pick = <T extends string>(known: readonly T[], value: unknown): T[] =>
    Array.isArray(value) ? known.filter((name) => value.includes(name)) : [...known];
  const said = raw as Record<string, unknown>;
  return {
    parts: pick(PART_NAMES, said.parts),
    sources: pick(SOURCE_NAMES, said.sources),
    commands: pick(COMMAND_NAMES, said.commands),
  };
}

// ---------------------------------------------------------------------------
// The vocabulary as the model reads it. Generated, so it can't drift from the rules.

const listOf = (names: readonly string[]) => names.join(", ");

/** An action in a few words, for the prompt. */
const spoken = (action: ActionShape) =>
  action.kind === "run" ? `runs ${action.command}` : action.kind === "set" ? `sets ${action.key}` : action.kind;

export function describeVocabulary(can: Capability = EVERYTHING): string {
  const parts = can.parts.map((name) => {
    const spec = partSpec(name);
    const fields = spec.fields.length ? ` Fields: ${listOf(spec.fields)}.` : "";
    const looks = spec.looks ? ` Looks: ${listOf(spec.looks)} (default ${spec.looks[0]}).` : "";
    const binds = spec.binds ? ` Binds a ${spec.binds} setting.` : "";
    const where =
      spec.where === "floating"
        ? " Has no slot or parent."
        : ` Goes ${[spec.where.slot ? "in a slot" : "", spec.where.in.length ? `in a ${spec.where.in.join(" or ")}` : ""].filter(Boolean).join(" or ")}.`;
    return `- ${name}: ${spec.doc}.${where}${fields}${looks}${binds}`;
  });
  const sources = can.sources.map((name) => {
    const spec = sourceSpec(name);
    const tap = spec.tap ? ` Tapping a row: ${spoken(spec.tap)}.` : "";
    const swipe = spec.swipe?.length ? ` Swiping a row: ${spec.swipe.map((s) => `${s.label} (${spoken(s.action)})`).join(", ")}.` : "";
    return `- ${name}: ${spec.doc}. Fields: ${listOf(Object.keys(spec.fields))}. Default look ${spec.look}.${tap}${swipe}`;
  });
  const looks = (Object.keys(LIST_LOOKS) as ListLook[]).map((name) => `- ${name}: ${LIST_LOOKS[name].doc}.`);
  const actions = ACTION_KINDS.filter((kind) => kind !== "run" || can.commands.length).map((kind) => `- ${kind}: ${ACTIONS[kind].doc}.`);
  const commands = can.commands.map((name) => {
    const spec = commandSpec(name);
    const args = Object.entries(spec.args).map(
      ([arg, about]) => `${arg}${about.required ? "" : " (optional)"}: ${about.doc}${about.oneOf ? ` (${about.oneOf.join(" or ")})` : ""}`,
    );
    return `- ${name}: ${spec.doc}.${args.length ? ` Args: ${args.join("; ")}.` : ""}`;
  });
  const formats = (Object.keys(FORMATS) as FormatName[]).map((name) => `${name} (${FORMATS[name]})`);
  return [
    "Parts:",
    ...parts,
    `Slots, the fixed places around the orb: ${listOf(SLOTS)}. "Leading" is the left side in English. The center belongs to the orb. top and bottom are always centred under the orb, wherever it is (the app does this, on every device and fold), and the corners sit at the screen's edges; you can't move anything off that line, and don't need to. Several parts can share a slot or a container; they line up by order.`,
    `Inside a panel, a button or menu with placement toolbar sits in the panel's top bar instead of its body. Parts nest at most ${MAX_DEPTH} deep, counting the panel.`,
    "Any part can change when the screen is wider than tall (an iPad or phone held sideways, an open Duo) with wide: wide.slot moves a part on the canvas to another slot (top-right buttons into the trailing column), wide.look draws it another way (a stack's row becomes a column), wide.hidden hides it. The app switches by itself as the device turns; set wide on each part that should change.",
    "Sources for a list:",
    ...sources,
    "List looks:",
    ...looks,
    `A list's row template (row: icon, title, subtitle, detail, checked) and its tap and swipe actions may use the source's fields as {field}, or {field|format} with a format of: ${formats.join(", ")}. Leave row, tap and swipe out to get the source's own, listed above; a list stored without them still has them.`,
    "A row's at and until name date fields ({start}, {end}), for the timeline look; its tint is a colour, #RRGGBB or a field holding one ({color}).",
    "A list of a source that takes a range shows the days in range: from (YYYY-MM-DD; leave it out for today, so it moves with the date) and days (1 to 62). Their day is days 1; this week from today is days 7; a whole month is from its first day with that month's number of days.",
    "Actions, for a button, a menu item, a row's tap, or a swipe (label, optional icon and destructive, and its action). Any action can have confirm: a short question asked before it happens, for anything that can't be taken back.",
    ...actions,
    ...(commands.length ? ["Commands for run:", ...commands] : []),
  ].join("\n");
}
