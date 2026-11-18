/// <reference types="vite/client" />
import agent from "@convex-dev/agent/test";
import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import type { CanvasState } from "./canvas";
import { hashToken } from "./identity";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const TOKEN = "t".repeat(64);

async function setup() {
  const t = convexTest(schema, modules);
  agent.register(t);
  const { installId } = await t.mutation(internal.installs.ensure, { tokenHash: await hashToken(TOKEN) });
  const canvas = async (): Promise<CanvasState> => JSON.parse(await t.query(api.canvas.get, { installToken: TOKEN }));
  const keys = async () => (await canvas()).components.map((c) => c.key).sort();
  const value = async (key: string) => (await canvas()).settings.find((s) => s.key === key)?.value;
  return { t, installId, canvas, keys, value };
}

/** The three components the model creates for "a menu that shows chat history". */
async function buildMenu(t: Awaited<ReturnType<typeof setup>>["t"], installId: any, batch: number) {
  for (const component of [
    { key: "history_panel", type: "panel", text: "Chat History" },
    { key: "history_list", type: "list", parent: "history_panel", source: "chat" },
    { key: "menu_button", type: "button", slot: "topLeading", icon: "line.3.horizontal", action: { kind: "open", panel: "history_panel" } },
  ]) {
    const result = await t.mutation(internal.canvas.setComponent, { installId, batch, component });
    expect(result.ok).toBe(true);
  }
}

describe("canvas", () => {
  test("an app that has never taken a turn sees an empty canvas with default settings", async () => {
    const t = convexTest(schema, modules);
    const canvas: CanvasState = JSON.parse(await t.query(api.canvas.get, { installToken: "n".repeat(64) }));
    expect(canvas.components).toEqual([]);
    expect(canvas.settings.map((s) => s.key)).toEqual(["model", "appearance", "handsFree", "microphone", "speakReplies", "voice", "statusText", "captions", "assistantName", "toolRouting", "voiceMode"]);
    expect(canvas.settings.find((s) => s.key === "model")?.value).toBe("anthropic:claude-opus-5-5");
  });

  test("a malformed token is refused", async () => {
    const t = convexTest(schema, modules);
    await expect(t.query(api.canvas.get, { installToken: "short" })).rejects.toThrow();
  });

  test("installs only see their own canvas", async () => {
    const { t, installId, keys } = await setup();
    await buildMenu(t, installId, 1);
    expect(await keys()).toEqual(["history_list", "history_panel", "menu_button"]);
    const other: CanvasState = JSON.parse(await t.query(api.canvas.get, { installToken: "o".repeat(64) }));
    expect(other.components).toEqual([]);
  });

  test("an invalid request changes nothing and explains itself", async () => {
    const { t, installId, keys } = await setup();
    const result = await t.mutation(internal.canvas.setComponent, {
      installId,
      batch: 1,
      component: { key: "menu_button", type: "button", slot: "topLeading", icon: "line.3.horizontal" },
    });
    expect(result).toMatchObject({ ok: false });
    expect(await keys()).toEqual([]);
    // Nothing was logged either, so undo has nothing to do.
    expect(await t.mutation(internal.canvas.undo, { installId })).toMatchObject({ undone: [] });
  });

  test("a panel can be stored as a drawer, and undo turns it back into a sheet", async () => {
    const { t, installId } = await setup();
    await buildMenu(t, installId, 1);
    const drawer = await t.mutation(internal.canvas.setComponent, {
      installId,
      batch: 2,
      component: { key: "history_panel", type: "panel", text: "Chat History", look: "drawerLeading" },
    });
    expect(drawer).toMatchObject({ ok: true, component: { look: "drawerLeading" } });

    const stored = async () => (await t.query(internal.canvas.snapshot, { installId })).components.find((c) => c.key === "history_panel");
    expect((await stored())?.look).toBe("drawerLeading");
    await t.mutation(internal.canvas.undo, { installId });
    expect((await stored())?.look).toBeUndefined();
  });

  test("the app gets each list with its source's look and rows filled in; the model sees what was stored", async () => {
    const { t, installId, canvas } = await setup();
    await buildMenu(t, installId, 1);
    await t.mutation(internal.canvas.setComponent, { installId, batch: 2, component: { key: "memory_list", type: "list", parent: "history_panel", source: "memories" } });
    const drawn = (await canvas()).components.find((c) => c.key === "memory_list");
    expect(drawn).toMatchObject({ look: "rows", row: { title: "{text}" }, swipe: [{ label: "Forget" }] });
    const stored = (await t.query(internal.canvas.snapshot, { installId })).components.find((c) => c.key === "memory_list");
    expect(stored).toEqual({ key: "memory_list", type: "list", parent: "history_panel", order: 1, source: "memories" });
  });

  test("a part the app can't draw is refused, with a reason", async () => {
    const { t, installId, keys } = await setup();
    await t.mutation(internal.settings.addCustom, { installId, batch: 1, key: "pages", label: "Pages", kind: "number", max: 400 });
    const refused = await t.mutation(internal.canvas.setComponent, {
      installId,
      batch: 2,
      component: { key: "pages_slider", type: "slider", slot: "top", bind: "pages" },
      can: { parts: ["button", "panel"], sources: [], commands: [] },
    });
    expect(refused).toMatchObject({ ok: false, error: expect.stringContaining("app update") });
    expect(await keys()).toEqual([]);
  });

  test("undo reverts a whole request, then the one before it", async () => {
    const { t, installId, keys } = await setup();
    await buildMenu(t, installId, 1);
    await t.mutation(internal.canvas.setComponent, { installId, batch: 2, component: { key: "input", type: "composer" } });
    expect(await keys()).toEqual(["history_list", "history_panel", "input", "menu_button"]);

    await t.mutation(internal.canvas.undo, { installId });
    expect(await keys()).toEqual(["history_list", "history_panel", "menu_button"]);
    await t.mutation(internal.canvas.undo, { installId });
    expect(await keys()).toEqual([]);
    expect(await t.mutation(internal.canvas.undo, { installId })).toMatchObject({ undone: [] });
  });

  test("undo restores a replaced component exactly, even when touched twice in one request", async () => {
    const { t, installId, canvas } = await setup();
    await t.mutation(internal.canvas.setComponent, { installId, batch: 1, component: { key: "note", type: "text", slot: "top", text: "first" } });
    await t.mutation(internal.canvas.setComponent, { installId, batch: 2, component: { key: "note", type: "text", slot: "top", text: "second" } });
    await t.mutation(internal.canvas.setComponent, { installId, batch: 2, component: { key: "note", type: "text", slot: "bottom", text: "third" } });
    await t.mutation(internal.canvas.undo, { installId });
    expect((await canvas()).components).toEqual([{ key: "note", type: "text", slot: "top", order: 0, text: "first" }]);
  });

  test("removing a panel removes its contents and names the orphaned button", async () => {
    const { t, installId, keys } = await setup();
    await buildMenu(t, installId, 1);
    const result = await t.mutation(internal.canvas.removeComponent, { installId, batch: 2, key: "history_panel" });
    expect(result).toEqual({ ok: true, removed: ["history_panel", "history_list"], buttonsLeftPointingAtIt: ["menu_button"] });
    expect(await keys()).toEqual(["menu_button"]);
    await t.mutation(internal.canvas.undo, { installId });
    expect(await keys()).toEqual(["history_list", "history_panel", "menu_button"]);
  });

  test("Safe Mode can clear the screen and bring it back, without touching settings", async () => {
    const { t, installId, keys, value } = await setup();
    await buildMenu(t, installId, 1);
    await t.mutation(api.settings.setFromApp, { installToken: TOKEN, key: "appearance", value: "dark" });

    expect(await t.mutation(api.canvas.resetFromApp, { installToken: TOKEN })).toEqual({ removed: 3 });
    expect(await keys()).toEqual([]);
    expect(await value("appearance")).toBe("dark");

    expect(await t.mutation(api.canvas.undoFromApp, { installToken: TOKEN })).toEqual({ undone: 3 });
    expect(await keys()).toEqual(["history_list", "history_panel", "menu_button"]);
  });

  test("two touches in the same millisecond still undo one at a time", async () => {
    const { t, value } = await setup();
    await t.mutation(api.settings.setFromApp, { installToken: TOKEN, key: "appearance", value: "dark" });
    await t.mutation(api.settings.setFromApp, { installToken: TOKEN, key: "handsFree", value: false });
    expect(await t.mutation(api.canvas.undoFromApp, { installToken: TOKEN })).toEqual({ undone: 1 });
    expect(await value("handsFree")).toBe(true);
    expect(await value("appearance")).toBe("dark");
  });

  test("Safe Mode actions need an install", async () => {
    const t = convexTest(schema, modules);
    await expect(t.mutation(api.canvas.undoFromApp, { installToken: "n".repeat(64) })).rejects.toThrow();
  });
});

describe("settings", () => {
  test("values are validated and coerced", async () => {
    const { t, installId, value } = await setup();
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 1, key: "handsFree", value: "off" })).toMatchObject({ ok: true });
    expect(await value("handsFree")).toBe(false);
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 2, key: "appearance", value: "Dark" })).toMatchObject({ ok: true });
    expect(await value("appearance")).toBe("dark");
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 3, key: "appearance", value: "purple" })).toMatchObject({ ok: false });
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 3, key: "volume", value: "11" })).toMatchObject({ ok: false });
    expect(await value("appearance")).toBe("dark");
  });

  test("undo covers settings: a changed value, and a setting that was added", async () => {
    const { t, installId, canvas, value } = await setup();
    await t.mutation(internal.settings.setValue, { installId, batch: 1, key: "appearance", value: "dark" });
    await t.mutation(internal.settings.addCustom, { installId, batch: 2, key: "pirateTalk", label: "Talk like a pirate", kind: "toggle", value: "true" });
    expect(await value("pirateTalk")).toBe(true);

    const first = await t.mutation(internal.canvas.undo, { installId });
    expect(first.undone).toEqual([{ what: "setting", key: "pirateTalk", now: expect.stringContaining("removed") }]);
    expect((await canvas()).settings.some((s) => s.key === "pirateTalk")).toBe(false);

    await t.mutation(internal.canvas.undo, { installId });
    expect(await value("appearance")).toBe("system");
  });

  test("one request that changes the screen and a setting undoes as one", async () => {
    const { t, installId, keys, value } = await setup();
    await t.mutation(internal.canvas.setComponent, { installId, batch: 5, component: { key: "input", type: "composer" } });
    await t.mutation(internal.settings.setValue, { installId, batch: 5, key: "speakReplies", value: false });
    await t.mutation(internal.canvas.undo, { installId });
    expect(await keys()).toEqual([]);
    expect(await value("speakReplies")).toBe(true);
  });

  test("custom settings: choices need options, built-ins are protected", async () => {
    const { t, installId, canvas } = await setup();
    expect(await t.mutation(internal.settings.addCustom, { installId, batch: 1, key: "tone", label: "Tone", kind: "choice", options: ["casual"] })).toMatchObject({ ok: false });
    expect(await t.mutation(internal.settings.addCustom, { installId, batch: 1, key: "model", label: "Model", kind: "text" })).toMatchObject({ ok: false });
    expect(await t.mutation(internal.settings.removeCustom, { installId, batch: 1, key: "appearance" })).toMatchObject({ ok: false });

    expect(await t.mutation(internal.settings.addCustom, { installId, batch: 2, key: "tone", label: "Tone", kind: "choice", options: ["casual", "formal"] })).toMatchObject({ ok: true });
    const tone = (await canvas()).settings.find((s) => s.key === "tone");
    expect(tone).toEqual({ key: "tone", label: "Tone", kind: "choice", value: "casual", custom: true, options: [
      { value: "casual", label: "casual" },
      { value: "formal", label: "formal" },
    ] });

    // A control for it can now go on screen, and removing the setting works.
    expect(await t.mutation(internal.canvas.setComponent, { installId, batch: 3, component: { key: "tone_control", type: "picker", slot: "top", bind: "tone" } })).toMatchObject({ ok: true });
    expect(await t.mutation(internal.settings.removeCustom, { installId, batch: 4, key: "tone" })).toEqual({ ok: true });
  });

  test("number and date settings keep to their kind and range", async () => {
    const { t, installId, canvas, value } = await setup();
    expect(await t.mutation(internal.settings.addCustom, { installId, batch: 1, key: "pages", label: "Pages", kind: "number", min: 0, max: 400 })).toMatchObject({
      ok: true,
      setting: { value: 0, min: 0, max: 400, step: 10 },
    });
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 2, key: "pages", value: "120" })).toMatchObject({ ok: true });
    expect(await value("pages")).toBe(120);
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 3, key: "pages", value: 500 })).toMatchObject({ ok: false });
    expect(await t.mutation(internal.settings.addCustom, { installId, batch: 4, key: "trip", label: "Trip", kind: "date", value: "2026-12-01T09:00:00-06:00" })).toMatchObject({ ok: true });
    expect(await t.mutation(internal.settings.setValue, { installId, batch: 5, key: "trip", value: "next tuesday-ish" })).toMatchObject({ ok: false });
    expect((await canvas()).settings.find((s) => s.key === "pages")).toMatchObject({ kind: "number", min: 0, max: 400 });
  });

  test("changing a setting by touch needs an install and a valid value", async () => {
    const { t } = await setup();
    await expect(t.mutation(api.settings.setFromApp, { installToken: "n".repeat(64), key: "appearance", value: "dark" })).rejects.toThrow();
    await expect(t.mutation(api.settings.setFromApp, { installToken: TOKEN, key: "appearance", value: "purple" })).rejects.toThrow();
  });
});

describe("showing something again from the history (issue #11)", () => {
  test("a closed temporary panel is kept, and comes back temporary with what was in it", async () => {
    const { t, installId, keys } = await setup();
    await t.mutation(internal.canvas.setComponent, { installId, batch: 1, component: { key: "week", type: "panel", text: "Week of November 24", temporary: true } });
    await t.mutation(internal.canvas.setComponent, { installId, batch: 1, component: { key: "week_list", type: "list", parent: "week", source: "calendar", look: "calendar", range: { from: "2026-11-24", days: 7 } } });

    expect(await t.mutation(api.canvas.dismissFromApp, { installToken: TOKEN, key: "week" })).toEqual({ removed: 2 });
    expect(await keys()).toEqual([]);
    const shown = await t.run((ctx) => ctx.db.query("shown").collect());
    expect(shown).toHaveLength(1);
    expect(shown[0]).toMatchObject({ title: "Week of November 24" });
    expect(shown[0].components.map((c) => c.key).sort()).toEqual(["week", "week_list"]);

    expect(await t.mutation(api.canvas.showAgainFromApp, { installToken: TOKEN, id: shown[0]._id })).toEqual({ key: "week" });
    expect(await keys()).toEqual(["week", "week_list"]);
    const back = (await t.query(internal.canvas.snapshot, { installId })).components;
    expect(back.find((c) => c.key === "week")?.temporary).toBe(true);
    expect(back.find((c) => c.key === "week_list")?.range).toEqual({ from: "2026-11-24", days: 7 });
    // Asking again while it is open changes nothing.
    expect(await t.mutation(api.canvas.showAgainFromApp, { installToken: TOKEN, id: shown[0]._id })).toEqual({ key: "week" });
    expect(await keys()).toEqual(["week", "week_list"]);
    // Closing it again keeps nothing new: the history already has it, on its own answer.
    await t.mutation(api.canvas.dismissFromApp, { installToken: TOKEN, key: "week" });
    expect(await t.run((ctx) => ctx.db.query("shown").collect())).toHaveLength(1);
  });

  test("a lasting panel isn't removed or kept by closing it", async () => {
    const { t, installId, keys } = await setup();
    await buildMenu(t, installId, 1);
    expect(await t.mutation(api.canvas.dismissFromApp, { installToken: TOKEN, key: "history_panel" })).toEqual({ removed: 0 });
    expect(await keys()).toEqual(["history_list", "history_panel", "menu_button"]);
  });
});
