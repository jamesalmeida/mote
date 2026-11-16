/// <reference types="vite/client" />
import agent from "@convex-dev/agent/test";
import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import type { CanvasState } from "./canvas";
import { hashToken } from "./identity";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const PHONE = "p".repeat(64);
const TABLET = "t".repeat(64);
const STRANGER = "s".repeat(64);
const SECRET = "x".repeat(64);

async function setup() {
  const t = convexTest(schema, modules);
  agent.register(t);
  const device = async (installToken: string): Promise<Id<"installs">> =>
    (await t.mutation(internal.installs.ensure, { tokenHash: await hashToken(installToken) })).installId;
  const join = (installToken: string, person = SECRET) => t.mutation(api.installs.join, { installToken, person });
  const remembered = async (installId: Id<"installs">) =>
    (await t.query(internal.memories.forInstall, { installId })).map((m) => m.text).sort();
  const setting = async (installToken: string, key: string) =>
    (JSON.parse(await t.query(api.canvas.get, { installToken })) as CanvasState).settings.find((s) => s.key === key)?.value;
  return { t, device, join, remembered, setting };
}

describe("a person's devices", () => {
  test("share what Mote remembers once both have presented the same secret", async () => {
    const { t, device, join, remembered } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    expect((await join(PHONE)).status).toBe("first");
    expect((await join(TABLET)).status).toBe("joined");

    await t.mutation(internal.memories.add, { installId: tablet, text: "Their partner is called Dana" });
    expect(await remembered(phone)).toEqual(["Their partner is called Dana"]);

    const [dana] = await t.query(internal.memories.forInstall, { installId: tablet });
    expect((await t.mutation(internal.memories.remove, { installId: phone, id: dana.id })).ok).toBe(true);
    expect(await remembered(tablet)).toEqual([]);
  });

  test("share settings, whichever one changes them", async () => {
    const { t, device, join, setting } = await setup();
    await device(PHONE);
    await device(TABLET);
    await join(PHONE);
    await join(TABLET);

    await t.mutation(api.settings.setFromApp, { installToken: TABLET, key: "appearance", value: "dark" });
    expect(await setting(PHONE, "appearance")).toBe("dark");
    await t.mutation(api.settings.setFromApp, { installToken: PHONE, key: "appearance", value: "light" });
    expect(await setting(TABLET, "appearance")).toBe("light");

    // Undo belongs to the device that made the change, and still reaches the shared value.
    await t.mutation(api.canvas.undoFromApp, { installToken: PHONE });
    expect(await setting(TABLET, "appearance")).toBe("dark");
  });

  test("keep their own screen", async () => {
    const { t, device, join } = await setup();
    const phone = await device(PHONE);
    await device(TABLET);
    await join(PHONE);
    await join(TABLET);
    await t.mutation(internal.canvas.setComponent, {
      installId: phone,
      batch: 1,
      component: { key: "note", type: "text", slot: "top", text: "Only here" },
    });
    const tablet: CanvasState = JSON.parse(await t.query(api.canvas.get, { installToken: TABLET }));
    expect(tablet.components).toEqual([]);
  });

  test("a device that joins brings what it had, and the home's version wins a clash", async () => {
    const { t, device, join, remembered, setting } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    await t.mutation(internal.memories.add, { installId: phone, text: "They are vegetarian" });
    await t.mutation(internal.memories.add, { installId: tablet, text: "they are VEGETARIAN" });
    await t.mutation(internal.memories.add, { installId: tablet, text: "Their dentist is Dr. Okafor" });
    await t.mutation(api.settings.setFromApp, { installToken: PHONE, key: "appearance", value: "dark" });
    await t.mutation(api.settings.setFromApp, { installToken: TABLET, key: "appearance", value: "light" });
    await t.mutation(api.settings.setFromApp, { installToken: TABLET, key: "assistantName", value: "Pip" });

    await join(PHONE);
    expect(await join(TABLET)).toEqual({ status: "joined", memories: 1, settings: 1 });

    expect(await remembered(phone)).toEqual(["Their dentist is Dr. Okafor", "They are vegetarian"]);
    expect(await remembered(tablet)).toEqual(await remembered(phone));
    expect(await setting(TABLET, "appearance")).toBe("dark");
    expect(await setting(PHONE, "assistantName")).toBe("Pip");
    // Nothing is left behind under the device that joined.
    const strays = await t.run(async (ctx) => [
      ...(await ctx.db.query("memories").withIndex("by_installId", (q) => q.eq("installId", tablet)).collect()),
      ...(await ctx.db.query("settings").withIndex("by_installId_and_key", (q) => q.eq("installId", tablet)).collect()),
    ]);
    expect(strays).toEqual([]);
  });

  test("saying it again changes nothing", async () => {
    const { device, join } = await setup();
    await device(PHONE);
    await device(TABLET);
    await join(PHONE);
    await join(TABLET);
    expect((await join(TABLET)).status).toBe("same");
    expect((await join(PHONE)).status).toBe("same");
  });

  test("with a different secret, or none, stay apart", async () => {
    const { t, device, join, remembered } = await setup();
    const phone = await device(PHONE);
    const stranger = await device(STRANGER);
    const quiet = await device(TABLET);
    await join(PHONE);
    await join(STRANGER, "y".repeat(64));
    await t.mutation(internal.memories.add, { installId: phone, text: "They live in Lisbon" });
    expect(await remembered(stranger)).toEqual([]);
    expect(await remembered(quiet)).toEqual([]);
    const [mine] = await t.query(internal.memories.forInstall, { installId: phone });
    expect((await t.mutation(internal.memories.remove, { installId: stranger, id: mine.id })).ok).toBe(false);
  });

  test("a new device can join before it has ever taken a turn", async () => {
    const { t, device, join, setting, remembered } = await setup();
    const phone = await device(PHONE);
    await join(PHONE);
    await t.mutation(api.settings.setFromApp, { installToken: PHONE, key: "assistantName", value: "Pip" });
    await t.mutation(internal.memories.add, { installId: phone, text: "They live in Lisbon" });

    expect((await join(TABLET)).status).toBe("joined");
    expect(await setting(TABLET, "assistantName")).toBe("Pip");
    expect(await remembered(await device(TABLET))).toEqual(["They live in Lisbon"]);
  });

  test("two devices that each made a secret end up together once one secret wins", async () => {
    // Both launched before iCloud had carried a secret across, so each made its own.
    const { t, device, join, remembered } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    await join(PHONE, "a".repeat(64));
    await join(TABLET, "b".repeat(64));
    await t.mutation(internal.memories.add, { installId: tablet, text: "They live in Lisbon" });
    // iCloud settles on the phone's; the tablet reads it and says so.
    expect((await join(TABLET, "a".repeat(64))).status).toBe("joined");
    expect(await remembered(phone)).toEqual(["They live in Lisbon"]);
    // Had it settled on the tablet's instead, the phone would follow the tablet's secret to the same place.
    expect((await join(PHONE, "b".repeat(64))).status).toBe("same");
  });

  test("a secret that is too short is refused", async () => {
    const { device, join } = await setup();
    await device(PHONE);
    await expect(join(PHONE, "short")).rejects.toThrow();
  });
});
