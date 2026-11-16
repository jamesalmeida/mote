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
  const screen = async (installToken: string) =>
    (JSON.parse(await t.query(api.canvas.get, { installToken })) as CanvasState).components.map((c) => c.key).sort();
  return { t, device, join, remembered, setting, screen };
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

    // Undo reverts the last change made on any of them, whichever device asks.
    await t.mutation(api.canvas.undoFromApp, { installToken: TABLET });
    expect(await setting(TABLET, "appearance")).toBe("dark");
    expect(await setting(PHONE, "appearance")).toBe("dark");
  });

  test("share one screen, and one undo", async () => {
    const { t, device, join, screen } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    await join(PHONE);
    await join(TABLET);
    await t.mutation(internal.canvas.setComponent, {
      installId: phone,
      batch: 1,
      component: { key: "note", type: "text", slot: "top", text: "From the phone" },
    });
    await t.mutation(internal.canvas.setComponent, {
      installId: tablet,
      batch: 2,
      component: { key: "hint", type: "text", slot: "bottom", text: "From the tablet" },
    });
    expect(await screen(TABLET)).toEqual(["hint", "note"]);
    expect(await screen(PHONE)).toEqual(["hint", "note"]);

    // The phone undoes what the tablet did last.
    await t.mutation(api.canvas.undoFromApp, { installToken: PHONE });
    expect(await screen(TABLET)).toEqual(["note"]);
    await t.mutation(api.canvas.resetFromApp, { installToken: TABLET });
    expect(await screen(PHONE)).toEqual([]);
  });

  test("share one conversation", async () => {
    const { t, device, join } = await setup();
    await device(PHONE);
    await device(TABLET);
    const turnFor = async (installToken: string) =>
      t.mutation(internal.installs.ensure, { tokenHash: await hashToken(installToken) });
    expect((await turnFor(TABLET)).threadId).not.toBe((await turnFor(PHONE)).threadId);
    await join(PHONE);
    await join(TABLET);
    expect((await turnFor(TABLET)).threadId).toBe((await turnFor(PHONE)).threadId);
    // Each is still itself: requests to the phone go to the device that asked.
    expect((await turnFor(TABLET)).installId).not.toBe((await turnFor(PHONE)).installId);
  });

  test("a device that joins brings the parts of its screen the home lacks", async () => {
    const { t, device, join, screen } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    const put = (installId: Id<"installs">, component: Record<string, unknown> & { key: string; type: string }) =>
      t.mutation(internal.canvas.setComponent, { installId, batch: 1, component });
    await put(phone, { key: "history_panel", type: "panel", text: "History" });
    await put(phone, { key: "history_button", type: "button", slot: "bottom", icon: "clock", action: { kind: "openPanel", panel: "history_panel" } });
    // The tablet has a panel by the same name, something inside it, and things of its own.
    await put(tablet, { key: "history_panel", type: "panel", text: "Chat" });
    await put(tablet, { key: "history_list", type: "list", parent: "history_panel", source: "chat.history" });
    await put(tablet, { key: "sound_toggle", type: "setting", slot: "topTrailing", settingKey: "speakReplies" });
    await put(tablet, { key: "notes_panel", type: "panel", text: "Notes" });
    await put(tablet, { key: "notes_button", type: "button", slot: "top", label: "Notes", action: { kind: "openPanel", panel: "notes_panel" } });

    await join(PHONE);
    expect(await join(TABLET)).toMatchObject({ status: "joined", screen: 4 });
    const together = ["history_button", "history_list", "history_panel", "notes_button", "notes_panel", "sound_toggle"];
    expect(await screen(PHONE)).toEqual(together);
    expect(await screen(TABLET)).toEqual(together);
    // The home's panel kept its own title.
    const state: CanvasState = JSON.parse(await t.query(api.canvas.get, { installToken: TABLET }));
    expect(state.components.find((c) => c.key === "history_panel")?.text).toBe("History");

    // Nothing is left under the tablet, so saying it again brings nothing.
    expect(await join(TABLET)).toMatchObject({ status: "same", screen: 0 });
    // What arrived is one change, and undo takes it back off.
    await t.mutation(api.canvas.undoFromApp, { installToken: PHONE });
    expect(await screen(TABLET)).toEqual(["history_button", "history_panel"]);
  });

  test("a device that joined before screens were shared brings its screen the next time it checks in", async () => {
    const { t, device, join, screen } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    await join(PHONE);
    // As the earlier server left it: joined, with its screen still under itself.
    await t.run(async (ctx) => {
      await ctx.db.patch("installs", tablet, { homeId: phone });
      await ctx.db.insert("components", { installId: tablet, key: "message_input", type: "textInput", slot: "bottom", order: 0 });
    });
    expect(await screen(TABLET)).toEqual([]);
    expect(await join(TABLET)).toMatchObject({ status: "same", screen: 1 });
    expect(await screen(PHONE)).toEqual(["message_input"]);
  });

  test("share connections, and a joining device brings its own", async () => {
    const { t, device, join } = await setup();
    const phone = await device(PHONE);
    const tablet = await device(TABLET);
    const connect = (installId: Id<"installs">, name: string, authorization: string) =>
      t.mutation(internal.connections.store, { installId, name, label: name, url: `https://${name}.example/mcp`, authorization, tools: [] });
    const names = async (installId: Id<"installs">) =>
      (await t.query(internal.connections.forTurn, { installId })).map((c) => `${c.name}:${c.authorization}`).sort();
    await connect(phone, "notes", "phone's");
    await connect(tablet, "notes", "tablet's");
    await connect(tablet, "tasks", "tablet's");
    await join(PHONE);
    expect(await join(TABLET)).toMatchObject({ connections: 1 });
    expect(await names(phone)).toEqual(["notes:phone's", "tasks:tablet's"]);
    expect(await names(tablet)).toEqual(await names(phone));

    await connect(tablet, "mail", "added on the tablet");
    expect(await names(phone)).toContain("mail:added on the tablet");
    await t.mutation(api.connections.remove, { installToken: PHONE, name: "mail" });
    expect(await names(tablet)).not.toContain("mail:added on the tablet");
    // No token is left lying under the device that joined.
    expect(await t.run((ctx) => ctx.db.query("connections").withIndex("by_installId_and_name", (q) => q.eq("installId", tablet)).collect())).toEqual([]);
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
    expect(await join(TABLET)).toEqual({ status: "joined", memories: 1, settings: 1, screen: 0, connections: 0 });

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
