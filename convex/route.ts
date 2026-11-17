import { listMessages } from "@convex-dev/agent";
import { noul, TypeSafeClient, type Questions } from "@typesafe-ai/sdk";
import { v } from "convex/values";
import { components } from "./_generated/api";
import { internalMutation, internalQuery } from "./_generated/server";
import type { Memory } from "./memories";

/**
 * Jev in front of a turn. Jev (TypeSafe's System One) answers many yes/no
 * questions about one piece of text in a single fast call: measured from
 * here, about 60 ms for thirty questions. So one call per message asks
 * everything worth knowing before the big model starts:
 *
 *   - which of Mote's tool groups the message will need, and
 *   - which of the person's memories bear on it.
 *
 * The memory answers are used: past `ALWAYS_SHOWN` memories they decide what
 * goes in the prompt. The tool answers are only recorded, next to the tools
 * the turn then really called, in the `routing` table. Every tool still goes
 * to the model every turn. That record is the evidence for whether tools can
 * later be withheld by group without the model being left unable to do
 * something; `report` reads it.
 *
 * Nothing here can fail a turn. No key, a slow answer or an error all come
 * back as a routing with no opinions, and the turn carries on as before.
 */

/** Each group, the question that selects it, and the tools in it. */
export const TOOL_GROUPS = {
  canvas: {
    asks: "change what is on the app's own screen: add, move, restyle or remove a button, panel, list, text field or other control, or undo such a change",
    tools: ["set_component", "remove_component", "undo_last_change", "clear_screen"],
  },
  settings: {
    asks: "change or add a preference, such as the voice, the AI model, dark mode, captions, or whether replies are spoken",
    tools: ["set_setting", "add_setting", "remove_setting"],
  },
  calendar: {
    asks: "read, add, move, rename or delete calendar events",
    tools: ["get_calendar_events", "create_calendar_event", "update_calendar_event", "delete_calendar_event", "get_calendars"],
  },
  reminders: {
    asks: "read, add, change, complete or delete reminders or to-dos",
    tools: ["get_reminders", "create_reminder", "update_reminder", "delete_reminder", "get_reminder_lists", "complete_reminder"],
  },
  timers: {
    asks: "start a timer, set an alarm, or check or cancel one",
    tools: ["start_timer", "set_alarm", "get_timers_and_alarms", "cancel_timer_or_alarm"],
  },
  activities: {
    asks: "keep something showing on the phone's lock screen or Dynamic Island, or change or remove it",
    tools: ["set_live_activity", "end_live_activity", "get_live_activities"],
  },
  screen: {
    asks: "look at the person's screen, or start or stop sharing it",
    tools: ["share_screen", "stop_sharing_screen"],
  },
  web: {
    asks: "look something up on the internet: news, prices, scores, weather, opening hours, or facts that change",
    tools: ["web_search"],
  },
  memory: {
    asks: "remember, recall or forget a fact about the person",
    tools: ["remember", "forget_memory", "search_memories"],
  },
  location: {
    asks: "know where the person is right now",
    tools: ["get_location"],
  },
  routines: {
    asks: "do something at a set time or on a schedule, such as a daily briefing",
    tools: ["set_routine", "remove_routine", "get_routines"],
  },
  requests: {
    asks: "do or build something an assistant app on a phone might not be able to do yet, or file an issue, bug report or feedback about the app",
    tools: ["request_feature"],
  },
  permissions: {
    asks: "know, show or change which of the phone's data and features the assistant may use, such as the calendar, location, microphone or notifications",
    tools: ["get_permissions"],
  },
  connections: {
    asks: "use one of the outside services the person has connected",
    tools: [],
  },
} as const satisfies Record<string, { asks: string; tools: readonly string[] }>;

export type ToolGroup = keyof typeof TOOL_GROUPS;

/** How sure Jev must be for a group to count as picked. Low on purpose: a group wrongly included costs little, one wrongly left out costs the request. */
export const PICKED = 0.2;
const JEV_TIMEOUT_MS = 1_500;
/** Memories per request; more go as several requests side by side. */
const MEMORIES_PER_CALL = 60;
const KEPT_DAYS = 30;

/** The group a tool belongs to. A connected service's tools are named `service__tool`. */
export function groupOf(tool: string): ToolGroup | null {
  if (tool.includes("__")) return "connections";
  for (const [group, { tools }] of Object.entries(TOOL_GROUPS)) {
    if ((tools as readonly string[]).includes(tool)) return group as ToolGroup;
  }
  return null;
}

export type Routing = {
  status: "ok" | "no_key" | "failed";
  ms: number;
  /** Jev's confidence, 0 to 1, that the message needs each group. Empty unless `ok`. */
  groups: Partial<Record<ToolGroup, number>>;
  /** Jev's confidence that each memory, by id, bears on the message. Null unless `ok`. */
  memories: Record<string, number> | null;
};

/** The groups Jev picked, most confident first. Pure. */
export function picked(routing: Routing): ToolGroup[] {
  return (Object.entries(routing.groups) as [ToolGroup, number][])
    .filter(([, sure]) => sure >= PICKED)
    .sort((a, b) => b[1] - a[1])
    .map(([group]) => group);
}

/** Picked groups, used groups, and the used ones Jev would have left out. Pure. */
export function compare(routing: Routing, toolsCalled: string[]) {
  const chosen = picked(routing);
  const used = [...new Set(toolsCalled.map(groupOf).filter((g): g is ToolGroup => g !== null))];
  return { picked: chosen, used, missed: used.filter((group) => !chosen.includes(group)) };
}

/**
 * Ask Jev about one message. `before` is what Mote last said, so that "yes,
 * do that" can be judged for what it agrees to. Never throws.
 */
export async function ask(args: { message: string; before?: string; memories: Memory[]; hasConnections: boolean }): Promise<Routing> {
  const started = Date.now();
  const nothing = (status: Routing["status"]): Routing => ({ status, ms: Date.now() - started, groups: {}, memories: null });
  const apiKey = process.env.TYPESAFE_API_KEY?.trim();
  if (!apiKey) return nothing("no_key");

  // Logging off so nothing the person said can reach the logs through the SDK.
  const client = new TypeSafeClient({ apiKey, logLevel: "off", timeout: JEV_TIMEOUT_MS, retry: { maxRetries: 0 } });
  const state = {
    ...(args.before ? { assistantJustSaid: args.before.slice(0, 400) } : {}),
    message: args.message.slice(0, 2_000),
  };

  const groupQuestions: Questions = {};
  for (const [group, { asks }] of Object.entries(TOOL_GROUPS)) {
    if (group === "connections" && !args.hasConnections) continue;
    groupQuestions[group] = noul(`To do what this message asks, would an assistant need to ${asks}?`);
  }
  // Ids stay here; Jev sees m0, m1… and can only answer about those.
  const batches: Memory[][] = [];
  for (let i = 0; i < args.memories.length; i += MEMORIES_PER_CALL) batches.push(args.memories.slice(i, i + MEMORIES_PER_CALL));
  const memoryQuestions = (batch: Memory[]): Questions =>
    Object.fromEntries(
      batch.map((memory, i) => [`m${i}`, noul(`Would knowing this fact about the person help answer the message? Fact: ${memory.text}`)]),
    );

  try {
    const [first, ...rest] = await Promise.all([
      client.systemOne({ model: "jev-latest", state, questions: { ...groupQuestions, ...memoryQuestions(batches[0] ?? []) } }),
      ...batches.slice(1).map((batch) => client.systemOne({ model: "jev-latest", state, questions: memoryQuestions(batch) })),
    ]);
    const groups: Routing["groups"] = {};
    for (const group of Object.keys(groupQuestions) as ToolGroup[]) {
      const answer = first.answers[group];
      if (answer?.type === "noul") groups[group] = answer.noul;
    }
    const memories: Record<string, number> = {};
    [first, ...rest].forEach((response, b) => {
      batches[b]?.forEach((memory, i) => {
        const answer = response.answers[`m${i}`];
        if (answer?.type === "noul") memories[memory.id] = answer.noul;
      });
    });
    return { status: "ok", ms: Date.now() - started, groups, memories };
  } catch (error) {
    console.warn("jev routing failed", error instanceof Error ? error.name : "unknown error");
    return nothing("failed");
  }
}

/** What Mote last said in this thread, for judging a short reply to it. */
export const lastReply = internalQuery({
  args: { threadId: v.string() },
  handler: async (ctx, { threadId }): Promise<string | null> => {
    const { page } = await listMessages(ctx, components.agent, {
      threadId,
      paginationOpts: { numItems: 4, cursor: null },
      excludeToolMessages: true,
    });
    const last = page.find((doc) => doc.message?.role === "assistant" && doc.text?.trim());
    return last?.text?.trim() ?? null;
  },
});

/** Keep what Jev picked beside what the turn used. Old rows are cleared a few at a time. */
export const record = internalMutation({
  args: {
    installId: v.id("installs"),
    status: v.string(),
    ms: v.number(),
    picked: v.array(v.string()),
    used: v.array(v.string()),
    mode: v.optional(v.string()),
    started: v.optional(v.array(v.string())),
    loaded: v.optional(v.array(v.string())),
    inputTokens: v.optional(v.number()),
    cachedInputTokens: v.optional(v.number()),
    outputTokens: v.optional(v.number()),
    firstTextMs: v.optional(v.number()),
    totalMs: v.optional(v.number()),
  },
  handler: async (ctx, row) => {
    await ctx.db.insert("routing", row);
    const stale = await ctx.db
      .query("routing")
      .withIndex("by_creation_time", (q) => q.lt("_creationTime", Date.now() - KEPT_DAYS * 86_400_000))
      .take(20);
    for (const old of stale) await ctx.db.delete(old._id);
  },
});

/**
 * How Jev's picks have compared with what turns used, and how the two
 * routing modes compare, over the most recent turns:
 * `npx convex run route:report`.
 *
 * `picks` is about Jev's predictions on every turn: `wouldHaveMissed` counts
 * turns that called a tool from a group Jev left out, which has to stay near
 * zero for "jev" mode to be safe. `modes` puts "all" (every tool every turn)
 * beside "jev" (only Jev's groups, with load_abilities as the way back):
 * tokens sent, time to first words, whole-turn time, and how often a held-back
 * group had to be loaded.
 */
export const report = internalQuery({
  args: {},
  handler: async (ctx) => {
    const rows = await ctx.db.query("routing").order("desc").take(1_000);
    const answered = rows.filter((row) => row.status === "ok");
    const missedBy: Record<string, number> = {};
    let wouldHaveMissed = 0;
    let usedTools = 0;
    let pickedTotal = 0;
    for (const row of answered) {
      pickedTotal += row.picked.length;
      if (row.used.length) usedTools += 1;
      const missed = row.used.filter((group) => !row.picked.includes(group));
      if (missed.length) wouldHaveMissed += 1;
      for (const group of missed) missedBy[group] = (missedBy[group] ?? 0) + 1;
    }
    const modes: Record<string, ReturnType<typeof summary>> = {};
    for (const mode of ["all", "jev"]) {
      const these = rows.filter((row) => (row.mode ?? "all") === mode);
      if (these.length) modes[mode] = summary(these);
    }
    return {
      picks: {
        turns: rows.length,
        answered: answered.length,
        unanswered: rows.length - answered.length,
        jevMsMedian: middle(answered.map((row) => row.ms)),
        jevMs95th: percentile(answered.map((row) => row.ms), 0.95),
        turnsThatUsedTools: usedTools,
        wouldHaveMissed,
        missedBy,
        groupsPickedPerTurn: answered.length ? Math.round((pickedTotal / answered.length) * 10) / 10 : null,
      },
      modes,
    };
  },
});

type RoutingRow = { inputTokens?: number; cachedInputTokens?: number; outputTokens?: number; firstTextMs?: number; totalMs?: number; loaded?: string[]; started?: string[] };

function percentile(values: number[], fraction: number): number | null {
  const sorted = values.filter((value) => Number.isFinite(value)).sort((a, b) => a - b);
  return sorted.length ? sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * fraction))] : null;
}

const middle = (values: number[]) => percentile(values, 0.5);
const numbers = (rows: RoutingRow[], pick: (row: RoutingRow) => number | undefined) =>
  rows.map(pick).filter((value): value is number => typeof value === "number");

/** One mode's turns in figures. Pure. */
export function summary(rows: RoutingRow[]) {
  const started = rows.filter((row) => row.started);
  return {
    turns: rows.length,
    inputTokensMedian: middle(numbers(rows, (row) => row.inputTokens)),
    cachedInputTokensMedian: middle(numbers(rows, (row) => row.cachedInputTokens)),
    outputTokensMedian: middle(numbers(rows, (row) => row.outputTokens)),
    firstTextMsMedian: middle(numbers(rows, (row) => row.firstTextMs)),
    totalMsMedian: middle(numbers(rows, (row) => row.totalMs)),
    totalMs95th: percentile(numbers(rows, (row) => row.totalMs), 0.95),
    groupsStartedPerTurn: started.length
      ? Math.round((started.reduce((sum, row) => sum + (row.started?.length ?? 0), 0) / started.length) * 10) / 10
      : null,
    turnsThatLoadedMore: rows.filter((row) => row.loaded?.length).length,
  };
}
