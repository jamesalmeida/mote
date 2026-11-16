import { ConvexError, v } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalAction, internalMutation, internalQuery, mutation, type MutationCtx, type QueryCtx } from "./_generated/server";
import type { Sent } from "./apns";
import { nextBatch } from "./changes";
import { findInstall, threadOf } from "./identity";
import { runTurn } from "./turns";

/**
 * Routines that run by themselves.
 *
 * A routine is made on the phone (`RoutineCenter`), which is where its list
 * lives. Left to itself the phone can only show a notification to tap. When
 * the phone can be reached by push, the server takes the job over: the app
 * copies its routines here, the server runs each one at its time as an
 * ordinary turn, and the answer is pushed to the phone as a notification.
 *
 * Things only the phone knows (calendar, reminders) are still fetched from
 * it: the server nudges the app awake with a silent push first, and the turn
 * carries on without them if the phone doesn't stir.
 */

export const MAX_ROUTINES = 20;
/** A run starts this long before the minute, so the answer lands close to it. */
const LEAD_MS = 8_000;
/** What a notification can hold, leaving room for the rest of the payload (Apple's limit is 4096 bytes). */
const MAX_BODY_BYTES = 3_000;

// MARK: When (pure)

export type Rule = {
  /** Repeating: minutes after midnight on the phone's clock. */
  minuteOfDay?: number;
  /** Repeating: 1 for Sunday to 7 for Saturday. Empty or absent means every day. */
  weekdays?: number[];
  /** Once: the moment, in milliseconds since 1970. */
  at?: number;
};

export function isZone(zone: string): boolean {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: zone });
    return true;
  } catch {
    return false;
  }
}

/** What a clock in `zone` reads at `instant`, as if that reading were UTC. */
function wallAsUTC(instant: number, zone: string): number {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: zone,
    hourCycle: "h23",
    year: "numeric",
    month: "numeric",
    day: "numeric",
    hour: "numeric",
    minute: "numeric",
    second: "numeric",
  }).formatToParts(new Date(instant));
  const read = (type: string) => Number(parts.find((part) => part.type === type)?.value ?? 0);
  return Date.UTC(read("year"), read("month") - 1, read("day"), read("hour"), read("minute"), read("second"));
}

/** The instant at which a clock in `zone` reads this date and time. */
function instantFor(year: number, month: number, day: number, minuteOfDay: number, zone: string): number {
  const wanted = Date.UTC(year, month - 1, day, Math.floor(minuteOfDay / 60), minuteOfDay % 60);
  let instant = wanted - (wallAsUTC(wanted, zone) - wanted);
  // The offset on the far side of a clock change differs; one more pass settles it.
  instant = wanted - (wallAsUTC(instant, zone) - instant);
  return instant;
}

/** When a routine next runs after `after`, or null for a one-off whose moment has gone. */
export function nextRun(rule: Rule, after: number, zone: string): number | null {
  if (rule.at !== undefined) return rule.at > after ? rule.at : null;
  if (rule.minuteOfDay === undefined) return null;
  const today = new Date(wallAsUTC(after, zone));
  for (let ahead = 0; ahead <= 8; ahead++) {
    const date = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate() + ahead));
    const weekday = date.getUTCDay() + 1;
    if (rule.weekdays?.length && !rule.weekdays.includes(weekday)) continue;
    const instant = instantFor(date.getUTCFullYear(), date.getUTCMonth() + 1, date.getUTCDate(), rule.minuteOfDay, zone);
    if (instant > after) return instant;
  }
  return null;
}

/** The date and time in `zone`, worded for the model the way the phone words it on an ordinary turn. */
export function clockIn(zone: string, instant: number): string {
  const words = new Intl.DateTimeFormat("en-US", { timeZone: zone, dateStyle: "full", timeStyle: "short" }).format(new Date(instant));
  const minutes = Math.round((wallAsUTC(instant, zone) - Math.floor(instant / 1000) * 1000) / 60_000);
  const pad = (n: number) => String(Math.floor(Math.abs(n))).padStart(2, "0");
  return `${words}, time zone ${zone}, UTC offset ${minutes < 0 ? "-" : "+"}${pad(minutes / 60)}:${pad(minutes % 60)}`;
}

/** The notification for an answer, as the JSON Apple expects. Long answers are cut to fit. */
export function answerPayload(title: string, answer: string): string {
  const encoder = new TextEncoder();
  let body = answer.replace(/\n{3,}/g, "\n\n").trim();
  while (encoder.encode(JSON.stringify(body)).length > MAX_BODY_BYTES) {
    body = `${body.slice(0, Math.floor(body.length * 0.9)).trimEnd()}…`;
  }
  return JSON.stringify({ aps: { alert: { title, body }, sound: "default", "thread-id": "routines" } });
}

/**
 * The notification for a routine that couldn't be run: the same one the
 * phone would have shown by itself, which runs the routine when tapped.
 */
export function tapPayload(title: string, prompt: string): string {
  return JSON.stringify({
    aps: { alert: { title, body: "Tap and Mote will tell you." }, sound: "default", "thread-id": "routines" },
    routineTitle: title,
    routinePrompt: prompt.slice(0, 1_000),
  });
}

// MARK: Where to push

/** Whether this server can push at all. */
function canPush(): boolean {
  return Boolean(process.env.APNS_KEY && process.env.APNS_KEY_ID && process.env.APNS_TEAM_ID);
}

/** The newest address for a device. There should only be one; nothing here breaks if there are more. */
async function targetOf(ctx: QueryCtx | MutationCtx, installId: Id<"installs">) {
  return await ctx.db
    .query("pushTargets")
    .withIndex("by_installId", (q) => q.eq("installId", installId))
    .order("desc")
    .first();
}

/** Whether the server, not the phone, delivers this device's routines. */
async function serverRuns(ctx: QueryCtx | MutationCtx, installId: Id<"installs">): Promise<boolean> {
  return canPush() && (await targetOf(ctx, installId)) !== null;
}

export const delivery = internalQuery({
  args: { installId: v.id("installs") },
  handler: async (ctx, { installId }): Promise<boolean> => serverRuns(ctx, installId),
});

/** The app hands over the address Apple gave it for this device. */
export const register = mutation({
  args: { installToken: v.string(), deviceToken: v.string(), sandbox: v.boolean() },
  handler: async (ctx, args): Promise<{ serverRuns: boolean }> => {
    const install = await findInstall(ctx, args.installToken);
    if (!install) throw new ConvexError({ code: "no_install", message: "Talk to Mote once first." });
    if (!/^[0-9a-f]{32,200}$/i.test(args.deviceToken)) {
      throw new ConvexError({ code: "bad_request", message: "That is not a device token." });
    }
    const existing = await ctx.db
      .query("pushTargets")
      .withIndex("by_installId", (q) => q.eq("installId", install._id))
      .take(10);
    for (const old of existing) await ctx.db.delete("pushTargets", old._id);
    await ctx.db.insert("pushTargets", { installId: install._id, deviceToken: args.deviceToken.toLowerCase(), sandbox: args.sandbox });
    return { serverRuns: canPush() };
  },
});

export const forget = internalMutation({
  args: { installId: v.id("installs"), deviceToken: v.string() },
  handler: async (ctx, { installId, deviceToken }): Promise<null> => {
    const target = await targetOf(ctx, installId);
    // Only the address that failed: the app may have registered a new one meanwhile.
    if (target && target.deviceToken === deviceToken) await ctx.db.delete("pushTargets", target._id);
    return null;
  },
});

// MARK: The list

const routineInput = v.object({
  key: v.string(),
  title: v.string(),
  prompt: v.string(),
  minuteOfDay: v.optional(v.number()),
  weekdays: v.optional(v.array(v.number())),
  at: v.optional(v.number()),
});

async function schedule(ctx: MutationCtx, routineId: Id<"routines">, due: number) {
  return await ctx.scheduler.runAt(Math.max(Date.now(), due - LEAD_MS), internal.routines.fire, { routineId, due });
}

async function cancel(ctx: MutationCtx, routine: Doc<"routines">) {
  if (!routine.scheduled) return;
  // Already run or already cancelled: nothing to stop.
  await ctx.scheduler.cancel(routine.scheduled).catch(() => null);
}

/**
 * The app's whole list of routines, replacing what the server had. The phone
 * is where they are made and changed, so its list wins. Answers whether the
 * server will deliver them; if not, the app keeps its own notifications.
 */
export const sync = mutation({
  args: { installToken: v.string(), zone: v.string(), routines: v.array(routineInput) },
  handler: async (ctx, args): Promise<{ serverRuns: boolean }> => {
    const install = await findInstall(ctx, args.installToken);
    // An app that has never taken a turn has no routines to copy.
    if (!install) return { serverRuns: false };
    if (!isZone(args.zone)) throw new ConvexError({ code: "bad_request", message: "Unknown time zone." });
    if (args.routines.length > MAX_ROUTINES) throw new ConvexError({ code: "bad_request", message: "Too many routines." });

    const now = Date.now();
    const existing = await ctx.db
      .query("routines")
      .withIndex("by_installId_and_key", (q) => q.eq("installId", install._id))
      .take(MAX_ROUTINES * 2);
    const wanted = new Map(args.routines.map((routine) => [routine.key, routine]));

    for (const row of existing) {
      const routine = wanted.get(row.key);
      const same =
        routine &&
        row.zone === args.zone &&
        row.title === routine.title &&
        row.prompt === routine.prompt &&
        row.minuteOfDay === routine.minuteOfDay &&
        row.at === routine.at &&
        JSON.stringify(row.weekdays ?? []) === JSON.stringify(routine.weekdays ?? []);
      // Untouched, and either still to come or a one-off already run: leave it be.
      if (same && (row.doneAt !== undefined || row.nextAt > now)) {
        wanted.delete(row.key);
        continue;
      }
      await cancel(ctx, row);
      await ctx.db.delete("routines", row._id);
    }

    for (const routine of wanted.values()) {
      const rule: Rule = { minuteOfDay: routine.minuteOfDay, weekdays: routine.weekdays, at: routine.at };
      if (rule.minuteOfDay !== undefined && !(rule.minuteOfDay >= 0 && rule.minuteOfDay < 1440)) continue;
      const nextAt = nextRun(rule, now, args.zone);
      if (nextAt === null) continue;
      const routineId = await ctx.db.insert("routines", {
        installId: install._id,
        key: routine.key.slice(0, 60),
        title: routine.title.slice(0, 60),
        prompt: routine.prompt.slice(0, 1_000),
        minuteOfDay: routine.minuteOfDay,
        weekdays: routine.weekdays?.length ? routine.weekdays : undefined,
        at: routine.at,
        zone: args.zone,
        nextAt,
      });
      await ctx.db.patch("routines", routineId, { scheduled: await schedule(ctx, routineId, nextAt) });
    }
    return { serverRuns: await serverRuns(ctx, install._id) };
  },
});

// MARK: Running one

type Run = {
  installId: Id<"installs">;
  threadId: string;
  batch: number;
  title: string;
  prompt: string;
  zone: string;
  target: { deviceToken: string; sandbox: boolean } | null;
};

/**
 * Claims a run and lines up the one after it, before any of the slow work,
 * so a run that fails can't stop a routine from coming round again.
 */
export const begin = internalMutation({
  args: { routineId: v.id("routines"), due: v.number() },
  handler: async (ctx, { routineId, due }): Promise<Run | null> => {
    const routine = await ctx.db.get("routines", routineId);
    // Changed or removed since this run was lined up, or a one-off that has had its turn.
    if (!routine || routine.nextAt !== due || routine.doneAt !== undefined) return null;
    const install = await ctx.db.get("installs", routine.installId);
    if (!install) return null;

    const rule: Rule = { minuteOfDay: routine.minuteOfDay, weekdays: routine.weekdays, at: routine.at };
    const following = nextRun(rule, Math.max(due, Date.now()), routine.zone);
    if (following === null) {
      // Kept, marked done, until the app stops listing it: deleting it now
      // would let the app's next copy of its list line it up a second time.
      await ctx.db.patch("routines", routineId, { doneAt: Date.now(), scheduled: undefined });
    } else {
      await ctx.db.patch("routines", routineId, { nextAt: following, scheduled: await schedule(ctx, routineId, following) });
    }

    const target = canPush() ? await targetOf(ctx, install._id) : null;
    return {
      installId: install._id,
      threadId: await threadOf(ctx, install),
      batch: await nextBatch(ctx, install._id),
      title: routine.title,
      prompt: routine.prompt,
      zone: routine.zone,
      target: target ? { deviceToken: target.deviceToken, sandbox: target.sandbox } : null,
    };
  },
});

/** What Mote is told when a routine fires. The app says the same words when one is tapped. */
export const routineMessage = (title: string, prompt: string) => `Routine: ${title}. ${prompt}`;

export const fire = internalAction({
  args: { routineId: v.id("routines"), due: v.number() },
  handler: async (ctx, args): Promise<null> => {
    const run: Run | null = await ctx.runMutation(internal.routines.begin, args);
    // With nowhere to push, the phone is showing its own notification for this one.
    if (!run?.target) return null;
    const push = (kind: "alert" | "background", payload: string, collapseId?: string): Promise<Sent> =>
      ctx.runAction(internal.apns.send, { ...run.target!, kind, payload, collapseId });

    // Stir the app so it can answer for the calendar and reminders. Not waited
    // on: the tools that need it wait a little themselves.
    void push("background", JSON.stringify({ aps: { "content-available": 1 }, mote: "wake" })).catch(() => null);

    let payload: string;
    try {
      const reply = await runTurn(ctx, {
        install: { installId: run.installId, threadId: run.threadId, batch: run.batch },
        text: routineMessage(run.title, run.prompt),
        now: clockIn(run.zone, args.due),
        surface: "routine",
      });
      payload = answerPayload(run.title, reply);
    } catch (error) {
      console.warn("routine could not be run; sending the one to tap", error);
      payload = tapPayload(run.title, run.prompt);
    }

    const sent = await push("alert", payload, `routine.${args.routineId}`);
    if (!sent.ok) {
      console.warn(`routine notification not delivered: ${sent.reason}`);
      if (sent.gone) await ctx.runMutation(internal.routines.forget, { installId: run.installId, deviceToken: run.target.deviceToken });
    }
    return null;
  },
});
