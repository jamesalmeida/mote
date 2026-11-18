import { defineSchema, defineTable } from "convex/server";
import { v } from "convex/values";
import { ACTION_KINDS, PART_NAMES, SETTING_KINDS, SLOTS } from "./vocabulary";

/**
 * Validators for the stored component tree. The names come from the
 * registry in `vocabulary.ts`; what each part may hold is checked there and
 * in `layout.ts`, so these only guard the shape.
 */
const literals = <T extends string>(names: readonly T[]) => {
  const [first, second, ...rest] = names.map((name) => v.literal(name));
  return v.union(first, second, ...rest);
};

export const slotValidator = literals(SLOTS);
export const partValidator = literals(PART_NAMES);

export const settingValueValidator = v.union(v.string(), v.boolean(), v.number());

/** What a button, menu item or row does. Strings may hold `{field}` references in a list. */
export const actionValidator = v.object({
  kind: literals(ACTION_KINDS),
  panel: v.optional(v.string()),
  text: v.optional(v.string()),
  key: v.optional(v.string()),
  value: v.optional(settingValueValidator),
  source: v.optional(v.string()),
  command: v.optional(v.string()),
  args: v.optional(v.record(v.string(), v.string())),
  confirm: v.optional(v.string()),
});

const choiceValidator = v.object({ label: v.string(), icon: v.optional(v.string()), action: actionValidator });

/**
 * One piece of UI the person asked for. This is the whole description: the
 * app has a native renderer per `type` and never receives code.
 */
export const componentFields = {
  /** Stable name chosen by the model, unique per person, e.g. `history_button`. */
  key: v.string(),
  type: partValidator,
  /** Canvas position. Exactly one of `slot` / `parent` is set, except panels (neither). */
  slot: v.optional(slotValidator),
  /** Key of the container (panel, section or stack) this sits inside. */
  parent: v.optional(v.string()),
  /** Inside a panel: in the top bar instead of the body. */
  placement: v.optional(v.literal("toolbar")),
  /** How it changes when the screen is wider than tall (landscape, an open Duo): another slot, another look, or hidden. */
  wide: v.optional(v.object({ slot: v.optional(slotValidator), look: v.optional(v.string()), hidden: v.optional(v.boolean()) })),
  /** Position among siblings in the same slot or container. */
  order: v.number(),
  label: v.optional(v.string()),
  /** SF Symbol name. */
  icon: v.optional(v.string()),
  /** A toggle drawn as a button: its symbol while off (`icon` is while on). */
  iconOff: v.optional(v.string()),
  /** Body of a text; title of a panel or section; placeholder of a composer. */
  text: v.optional(v.string()),
  /** A section's note under it. */
  footer: v.optional(v.string()),
  /** How it is drawn; the allowed looks are per part (`vocabulary.ts`). */
  look: v.optional(v.string()),
  /** An image's https address. */
  url: v.optional(v.string()),
  /** A control's setting key. */
  bind: v.optional(v.string()),
  /** A progress part's fixed value, 0 to 100. */
  value: v.optional(v.number()),
  /** A composer that can also send photos. */
  attach: v.optional(v.boolean()),
  action: v.optional(actionValidator),
  /** A menu's choices. */
  items: v.optional(v.array(choiceValidator)),
  /** A list's source, row template, and what tapping or swiping a row does. */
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
  /** A ranged source's days: from (YYYY-MM-DD, absent for today) and how many. */
  range: v.optional(v.object({ from: v.optional(v.string()), days: v.number() })),
  /** A panel that opens by itself and is removed once closed. */
  temporary: v.optional(v.boolean()),
  /** A temporary panel put back from the history: the `shown` record it came from. */
  shownFrom: v.optional(v.string()),
  tap: v.optional(actionValidator),
  swipe: v.optional(
    v.array(v.object({ label: v.string(), icon: v.optional(v.string()), destructive: v.optional(v.boolean()), action: actionValidator })),
  ),
};

/** The definition of a setting the person added (built-ins are defined in code). */
export const customSettingValidator = v.object({
  label: v.string(),
  kind: literals(SETTING_KINDS),
  options: v.optional(v.array(v.string())),
  /** For a number. */
  min: v.optional(v.number()),
  max: v.optional(v.number()),
  step: v.optional(v.number()),
});

export default defineSchema({
  /**
   * One row per app install. Identity is anonymous for now: the app holds a
   * random secret in its Keychain and we store only its SHA-256. Sign in with
   * Apple later attaches a real account to the same row.
   *
   * Conversation history lives in the agent component's thread (`threadId`).
   */
  installs: defineTable({
    tokenHash: v.string(),
    threadId: v.string(),
    /** Another of the same person's devices, whose memories and settings this one uses. See `identity.ownerOf`. */
    homeId: v.optional(v.id("installs")),
  }).index("by_tokenHash", ["tokenHash"]),

  /**
   * A person with more than one device. Their devices hold one secret in
   * common (it travels between them in iCloud Keychain) and each presents it;
   * only its SHA-256 is kept. `homeId` is the device whose memories and
   * settings they all use.
   */
  people: defineTable({
    secretHash: v.string(),
    homeId: v.id("installs"),
  }).index("by_secretHash", ["secretHash"]),

  /** The person's UI tree, one row per component. Parts nest by `parent`. */
  components: defineTable({ installId: v.id("installs"), ...componentFields }).index("by_installId_and_key", [
    "installId",
    "key",
  ]),

  /**
   * Stored setting values, plus the definition of any setting the person
   * added. Built-in settings are defined in code (`settings.ts`) and only get
   * a row once changed from their default.
   */
  settings: defineTable({
    installId: v.id("installs"),
    key: v.string(),
    value: settingValueValidator,
    /** Present only for settings the person asked Mote to add. */
    custom: v.optional(customSettingValidator),
  }).index("by_installId_and_key", ["installId", "key"]),

  /**
   * An outside service the person connected, reached over MCP. Its tools are
   * listed once when it is added (and on refresh) and cached here, so a turn
   * doesn't pay a round trip to every service just to learn what it offers.
   *
   * `authorization` is a secret. It is written by `connections:add`, read
   * only by internal code that calls the service, and never returned to the
   * app or shown to the model.
   */
  connections: defineTable({
    installId: v.id("installs"),
    /** Short slug, unique per install; prefixes the tool names the model sees. */
    name: v.string(),
    label: v.string(),
    url: v.string(),
    authorization: v.optional(v.string()),
    tools: v.array(
      v.object({
        name: v.string(),
        description: v.string(),
        /** The tool's JSON Schema, as text. */
        inputSchema: v.string(),
      }),
    ),
  }).index("by_installId_and_name", ["installId", "name"]),

  /** An image the person sent: who it belongs to and where its bytes are. */
  attachments: defineTable({
    installId: v.id("installs"),
    storageId: v.id("_storage"),
    mediaType: v.string(),
    bytes: v.number(),
  }).index("by_installId", ["installId"]),

  /**
   * Work the model has asked the phone to do: read the calendar, add a
   * reminder. Only the app can touch the person's phone data, so the turn
   * queues a request here, the app (which is watching) carries it out and
   * writes the result back, and the turn picks it up. `args` and `result`
   * are JSON text; their shape belongs to the tool, not the schema.
   */
  deviceActions: defineTable({
    installId: v.id("installs"),
    tool: v.string(),
    args: v.string(),
    status: v.union(v.literal("pending"), v.literal("done"), v.literal("failed")),
    /** JSON on success; a plain sentence on failure. */
    result: v.optional(v.string()),
  }).index("by_installId_and_status", ["installId", "status"]),

  /** One lasting fact Mote keeps about a person between conversations. See `memories.ts`. */
  memories: defineTable({
    installId: v.id("installs"),
    text: v.string(),
  }).index("by_installId", ["installId"]),

  /** The address Apple gave a device for push notifications. One per install. See `routines.ts`. */
  pushTargets: defineTable({
    installId: v.id("installs"),
    deviceToken: v.string(),
    /** Issued by Apple's sandbox service (a build run from Xcode) rather than the live one. */
    sandbox: v.boolean(),
  }).index("by_installId", ["installId"]),

  /**
   * The server's copy of a device's routines, so it can run them at their
   * time. The phone's list is the original; `routines.sync` replaces this one.
   */
  routines: defineTable({
    installId: v.id("installs"),
    key: v.string(),
    title: v.string(),
    prompt: v.string(),
    /** Repeating: minutes after midnight in `zone`. */
    minuteOfDay: v.optional(v.number()),
    /** Repeating: 1 for Sunday to 7 for Saturday; absent means every day. */
    weekdays: v.optional(v.array(v.number())),
    /** Once: the moment, in milliseconds since 1970. */
    at: v.optional(v.number()),
    /** The phone's time zone when the list was last copied. */
    zone: v.string(),
    /** When it next runs. */
    nextAt: v.number(),
    /** The run lined up for `nextAt`. */
    scheduled: v.optional(v.id("_scheduled_functions")),
    /** A one-off that has run, kept until the phone stops listing it. */
    doneAt: v.optional(v.number()),
  }).index("by_installId_and_key", ["installId", "key"]),

  /**
   * Something a person asked for that Mote couldn't do, filed as an issue for
   * the people who build it. One row per issue; the same request again adds
   * to `asks` and to the issue instead of opening another. See `requests.ts`.
   */
  requests: defineTable({
    /** The title boiled down, which is how a repeat is recognised. */
    slug: v.string(),
    title: v.string(),
    issue: v.number(),
    asks: v.number(),
  }).index("by_slug", ["slug"]),

  /**
   * What Jev said a turn would need next to what the turn then used. No words
   * from the conversation are kept, only tool-group names. See `route.ts`.
   */
  routing: defineTable({
    installId: v.id("installs"),
    status: v.string(),
    ms: v.number(),
    picked: v.array(v.string()),
    used: v.array(v.string()),
    /** "all" (every tool) or "jev" (Jev's groups); absent on rows from before the switch existed. */
    mode: v.optional(v.string()),
    /** In "jev" mode: the groups the turn started with, and any loaded mid-turn. */
    started: v.optional(v.array(v.string())),
    loaded: v.optional(v.array(v.string())),
    /** What the turn cost and how long it took, from the person sending to the last word. */
    inputTokens: v.optional(v.number()),
    cachedInputTokens: v.optional(v.number()),
    outputTokens: v.optional(v.number()),
    firstTextMs: v.optional(v.number()),
    totalMs: v.optional(v.number()),
  }),

  /**
   * What a temporary panel showed, kept when it is closed, so the answer it
   * belonged to can show it again from the history. `at` is when the panel
   * was made: the history attaches it to the first answer after that.
   */
  shown: defineTable({
    installId: v.id("installs"),
    at: v.number(),
    title: v.string(),
    components: v.array(v.object(componentFields)),
  }).index("by_installId_and_at", ["installId", "at"]),

  /**
   * Undo log for everything a person can change: components and settings.
   * Everything changed during one turn shares a `batch`, so "undo that"
   * reverts the whole request, not one tool call. The snapshot is the state
   * before the change; an absent snapshot means the thing did not exist.
   */
  changes: defineTable({
    installId: v.id("installs"),
    batch: v.number(),
    target: v.union(v.literal("component"), v.literal("setting")),
    key: v.string(),
    component: v.optional(v.object(componentFields)),
    setting: v.optional(v.object({ value: settingValueValidator, custom: v.optional(customSettingValidator) })),
  }).index("by_installId_and_batch", ["installId", "batch"]),
});
