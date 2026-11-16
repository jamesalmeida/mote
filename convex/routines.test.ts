/// <reference types="vite/client" />
import agent from "@convex-dev/agent/test";
import { convexTest } from "convex-test";
import { afterEach, beforeEach, describe, expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import { hashToken } from "./identity";
import { answerPayload, clockIn, isZone, nextRun, tapPayload } from "./routines";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const LA = "America/Los_Angeles";
const at = (iso: string) => new Date(iso).getTime();
const iso = (ms: number | null) => (ms === null ? null : new Date(ms).toISOString());

describe("when a routine next runs", () => {
  test("later today if the time is still to come, otherwise tomorrow", () => {
    // 07:00 in Los Angeles in November is 15:00 UTC.
    expect(iso(nextRun({ minuteOfDay: 8 * 60 }, at("2026-11-16T15:00:00Z"), LA))).toBe("2026-11-16T16:00:00.000Z");
    expect(iso(nextRun({ minuteOfDay: 8 * 60 }, at("2026-11-16T16:00:00Z"), LA))).toBe("2026-11-17T16:00:00.000Z");
  });

  test("only on its days", () => {
    // Monday 16 November 2026, 09:00 there. Weekdays only (2 to 6): next is Tuesday.
    const weekdays = { minuteOfDay: 8 * 60, weekdays: [2, 3, 4, 5, 6] };
    expect(iso(nextRun(weekdays, at("2026-11-16T17:00:00Z"), LA))).toBe("2026-11-17T16:00:00.000Z");
    // From Friday morning after eight, the next weekday is Monday.
    expect(iso(nextRun(weekdays, at("2026-11-20T17:00:00Z"), LA))).toBe("2026-11-23T16:00:00.000Z");
    // Sundays only.
    expect(iso(nextRun({ minuteOfDay: 600, weekdays: [1] }, at("2026-11-16T17:00:00Z"), LA))).toBe("2026-11-22T18:00:00.000Z");
  });

  test("keeps to the clock on the wall when the clocks change", () => {
    // Clocks go forward in Los Angeles on 8 March 2026: 08:00 moves from 16:00 UTC to 15:00 UTC.
    expect(iso(nextRun({ minuteOfDay: 8 * 60 }, at("2026-03-07T17:00:00Z"), LA))).toBe("2026-03-08T15:00:00.000Z");
    // And back on 1 November 2026.
    expect(iso(nextRun({ minuteOfDay: 8 * 60 }, at("2026-10-31T16:00:00Z"), LA))).toBe("2026-11-01T16:00:00.000Z");
  });

  test("goes by the phone's zone, including ones off the hour", () => {
    // 06:30 in India is 01:00 UTC.
    expect(iso(nextRun({ minuteOfDay: 6 * 60 + 30 }, at("2026-11-16T00:00:00Z"), "Asia/Kolkata"))).toBe("2026-11-16T01:00:00.000Z");
  });

  test("a one-off runs once", () => {
    const moment = at("2026-11-16T18:00:00Z");
    expect(nextRun({ at: moment }, moment - 1, LA)).toBe(moment);
    expect(nextRun({ at: moment }, moment, LA)).toBeNull();
  });

  test("a made-up zone is refused", () => {
    expect(isZone(LA)).toBe(true);
    expect(isZone("Mars/Olympus_Mons")).toBe(false);
  });
});

describe("what a routine sends", () => {
  test("the model is told the time on their phone", () => {
    const clock = clockIn(LA, at("2026-11-16T16:00:00Z"));
    expect(clock).toContain("Monday, November 16, 2026");
    expect(clock).toContain("8:00");
    expect(clock).toContain(`time zone ${LA}, UTC offset -08:00`);
    expect(clockIn("Asia/Kolkata", at("2026-11-16T16:00:00Z"))).toContain("UTC offset +05:30");
  });

  test("the answer is the notification, cut to what Apple will carry", () => {
    const short = JSON.parse(answerPayload("Morning brief", "Two meetings today.\n\n\n\nDentist at three."));
    expect(short.aps.alert).toEqual({ title: "Morning brief", body: "Two meetings today.\n\nDentist at three." });
    const long = answerPayload("Morning brief", "é".repeat(9_000));
    expect(new TextEncoder().encode(long).length).toBeLessThan(4_096);
    expect(JSON.parse(long).aps.alert.body.endsWith("…")).toBe(true);
  });

  test("one that couldn't be run can still be tapped", () => {
    const payload = JSON.parse(tapPayload("Morning brief", "Tell them their day."));
    expect(payload.routineTitle).toBe("Morning brief");
    expect(payload.routinePrompt).toBe("Tell them their day.");
  });
});

describe("the server's copy of the routines", () => {
  const TOKEN = "t".repeat(64);
  const DEVICE = "ab".repeat(32);
  const brief = { key: "morning_brief", title: "Morning brief", prompt: "Tell them their day.", minuteOfDay: 480, weekdays: [2, 3, 4, 5, 6] };
  const saved = { ...process.env };

  beforeEach(() => {
    process.env.APNS_KEY = "k";
    process.env.APNS_KEY_ID = "i";
    process.env.APNS_TEAM_ID = "t";
  });
  afterEach(() => {
    process.env = { ...saved };
  });

  async function setup() {
    const t = convexTest(schema, modules);
    agent.register(t);
    const { installId } = await t.mutation(internal.installs.ensure, { tokenHash: await hashToken(TOKEN) });
    const sync = (routines: object[], zone = LA) => t.mutation(api.routines.sync, { installToken: TOKEN, zone, routines: routines as never });
    const rows = () => t.run((ctx) => ctx.db.query("routines").collect());
    return { t, installId, sync, rows };
  }

  test("the phone keeps delivering until the server has somewhere to push", async () => {
    const { t, sync } = await setup();
    expect(await sync([brief])).toEqual({ serverRuns: false });
    expect(await t.mutation(api.routines.register, { installToken: TOKEN, deviceToken: DEVICE, sandbox: true })).toEqual({ serverRuns: true });
    expect(await sync([brief])).toEqual({ serverRuns: true });
  });

  test("and keeps delivering if the server has no key", async () => {
    const { t, sync } = await setup();
    delete process.env.APNS_KEY;
    expect(await t.mutation(api.routines.register, { installToken: TOKEN, deviceToken: DEVICE, sandbox: true })).toEqual({ serverRuns: false });
    expect(await sync([brief])).toEqual({ serverRuns: false });
  });

  test("copying the same list again leaves a routine's run alone; changing it lines up a new one", async () => {
    const { sync, rows } = await setup();
    await sync([brief]);
    const [first] = await rows();
    expect(first.nextAt).toBeGreaterThan(Date.now());
    expect(first.scheduled).toBeDefined();

    await sync([brief]);
    expect((await rows())[0]._id).toBe(first._id);

    await sync([{ ...brief, minuteOfDay: 540 }]);
    const [changed] = await rows();
    expect(changed._id).not.toBe(first._id);
    expect(changed.minuteOfDay).toBe(540);

    await sync([]);
    expect(await rows()).toEqual([]);
  });

  test("a run claims its turn and lines up the next; a stale one is turned away", async () => {
    const { t, sync, rows } = await setup();
    await t.mutation(api.routines.register, { installToken: TOKEN, deviceToken: DEVICE, sandbox: false });
    await sync([brief]);
    const [row] = await rows();

    const run = await t.mutation(internal.routines.begin, { routineId: row._id, due: row.nextAt });
    expect(run?.title).toBe("Morning brief");
    expect(run?.target).toEqual({ deviceToken: DEVICE, sandbox: false });
    const [after] = await rows();
    expect(after.nextAt).toBeGreaterThan(row.nextAt);

    // The same run arriving twice, or one lined up before the routine changed.
    expect(await t.mutation(internal.routines.begin, { routineId: row._id, due: row.nextAt })).toBeNull();
  });

  test("a one-off that has run is not lined up again while the phone still lists it", async () => {
    const { t, sync, rows } = await setup();
    const once = { key: "score", title: "The score", prompt: "Read them the score.", at: Date.now() + 60_000 };
    await sync([once]);
    const [row] = await rows();
    expect(await t.mutation(internal.routines.begin, { routineId: row._id, due: row.nextAt })).not.toBeNull();

    await sync([once]);
    const [still] = await rows();
    expect(still._id).toBe(row._id);
    expect(still.doneAt).toBeDefined();
    expect(await t.mutation(internal.routines.begin, { routineId: row._id, due: row.nextAt })).toBeNull();

    await sync([]);
    expect(await rows()).toEqual([]);
  });

  test("an address Apple no longer knows is dropped, unless the app has given a newer one", async () => {
    const { t, installId, sync } = await setup();
    await t.mutation(api.routines.register, { installToken: TOKEN, deviceToken: DEVICE, sandbox: true });
    await t.mutation(internal.routines.forget, { installId, deviceToken: "cd".repeat(32) });
    expect(await sync([])).toEqual({ serverRuns: true });
    await t.mutation(internal.routines.forget, { installId, deviceToken: DEVICE });
    expect(await sync([])).toEqual({ serverRuns: false });
  });

  test("nonsense is refused", async () => {
    const { t, sync } = await setup();
    await expect(sync([brief], "Mars/Olympus_Mons")).rejects.toThrow();
    await expect(t.mutation(api.routines.register, { installToken: TOKEN, deviceToken: "not a token", sandbox: true })).rejects.toThrow();
  });
});
