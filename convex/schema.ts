import { defineSchema, defineTable } from "convex/server";
import { v } from "convex/values";

/** Where a component sits on the canvas. The center belongs to the orb. */
export const slotValidator = v.union(
  v.literal("topLeading"),
  v.literal("top"),
  v.literal("topTrailing"),
  v.literal("leading"),
  v.literal("trailing"),
  v.literal("bottomLeading"),
  v.literal("bottom"),
  v.literal("bottomTrailing"),
);

export const componentTypeValidator = v.union(
  v.literal("button"),
  v.literal("panel"),
  v.literal("list"),
  v.literal("text"),
  v.literal("textInput"),
  v.literal("setting"),
);

/** Data a list can show. Grows as connectors arrive. */
export const sourceValidator = v.union(
  v.literal("chat.history"),
  v.literal("settings.all"),
  v.literal("models.available"),
  // Read by the app straight from the phone; the data never passes through the server.
  v.literal("calendar.today"),
  v.literal("calendar.upcoming"),
  v.literal("reminders.open"),
  v.literal("alarms.all"),
  /** What Mote remembers about the person; they can swipe one away to forget it. */
  v.literal("memories.all"),
);

/** How a panel appears. A missing style is a sheet. */
export const panelStyleValidator = v.union(v.literal("sheet"), v.literal("drawerLeading"), v.literal("drawerTrailing"));

export const actionValidator = v.union(
  v.object({ kind: v.literal("openPanel"), panel: v.string() }),
  v.object({ kind: v.literal("closePanel") }),
  v.object({ kind: v.literal("sendMessage"), text: v.string() }),
  /** Pick a photo and send it, with these words if any. */
  v.object({
    kind: v.literal("sendImage"),
    text: v.optional(v.string()),
    /** Always the camera, or always the library; absent asks each time. */
    from: v.optional(v.union(v.literal("camera"), v.literal("library"))),
  }),
  v.object({ kind: v.literal("setSetting"), key: v.string(), value: v.union(v.string(), v.boolean()) }),
  v.object({ kind: v.literal("startListening") }),
  /** Start sharing the screen with Mote, or stop if already sharing. */
  v.object({ kind: v.literal("shareScreen") }),
  /** Hand the conversation to the phone's share sheet as a text file. */
  v.object({ kind: v.literal("exportChat") }),
);

/**
 * One piece of UI the person asked for. This is the whole description: the
 * app has a native renderer per `type` and never receives code.
 */
export const componentFields = {
  /** Stable name chosen by the model, unique per install, e.g. `history_button`. */
  key: v.string(),
  type: componentTypeValidator,
  /** Canvas position. Exactly one of `slot` / `parent` is set, except panels (neither). */
  slot: v.optional(slotValidator),
  /** Key of the panel this component lives inside. */
  parent: v.optional(v.string()),
  /** Position among siblings in the same slot or panel. */
  order: v.number(),
  label: v.optional(v.string()),
  /** SF Symbol name. */
  icon: v.optional(v.string()),
  /** Body of a `text`; title of a `panel`; placeholder of a `textInput`. */
  text: v.optional(v.string()),
  source: v.optional(sourceValidator),
  /** Panels only: a sheet from the bottom, or a drawer from one side. */
  style: v.optional(panelStyleValidator),
  /** `textInput` only: photos can be attached to a message. */
  attach: v.optional(v.boolean()),
  /** Which setting a `setting` component controls. */
  settingKey: v.optional(v.string()),
  action: v.optional(actionValidator),
};

export const settingValueValidator = v.union(v.string(), v.boolean());

/** The definition of a setting the person added (built-ins are defined in code). */
export const customSettingValidator = v.object({
  label: v.string(),
  kind: v.union(v.literal("toggle"), v.literal("choice"), v.literal("text")),
  options: v.optional(v.array(v.string())),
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

  /** The person's UI tree, one row per component. */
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
  }),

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
