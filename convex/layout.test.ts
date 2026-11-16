import { describe, expect, test } from "vitest";
import { buildComponent, danglingButtons, removalSet, type Component } from "./layout";
import type { SettingView } from "./settings";

const settings: SettingView[] = [
  { key: "appearance", label: "Appearance", kind: "choice", value: "system", custom: false, options: [
    { value: "system", label: "Match the device" },
    { value: "dark", label: "Dark" },
  ] },
  { key: "handsFree", label: "Keep listening", kind: "toggle", value: true, custom: false },
];

const panel: Component = { key: "history_panel", type: "panel", order: 0, text: "Chat History" };

function expectError(result: ReturnType<typeof buildComponent>, fragment: string) {
  expect(result.ok).toBe(false);
  if (!result.ok) expect(result.error).toContain(fragment);
}

describe("buildComponent", () => {
  test("a menu button that opens an existing panel", () => {
    const result = buildComponent(
      { key: "menu_button", type: "button", slot: "topLeading", icon: "line.3.horizontal", action: { kind: "openPanel", panel: "history_panel" } },
      [panel],
      settings,
    );
    expect(result).toEqual({
      ok: true,
      component: {
        key: "menu_button",
        type: "button",
        slot: "topLeading",
        order: 0,
        icon: "line.3.horizontal",
        action: { kind: "openPanel", panel: "history_panel" },
      },
    });
  });

  test("a button must do something, and its panel must exist first", () => {
    expectError(buildComponent({ key: "b", type: "button", slot: "top", label: "Go" }, [], settings), "needs an action");
    expectError(
      buildComponent({ key: "b", type: "button", slot: "top", label: "Go", action: { kind: "openPanel", panel: "nope" } }, [], settings),
      "Create the panel first",
    );
  });

  test("empty strings from the model are treated as absent", () => {
    const result = buildComponent(
      { key: "hello", type: "text", slot: "top", text: "Hi", label: "", icon: "", parent: "" },
      [],
      settings,
    );
    expect(result.ok && result.component).toEqual({ key: "hello", type: "text", slot: "top", order: 0, text: "Hi" });
  });

  test("placement: a slot or a parent, never both, and lists only inside panels", () => {
    expectError(buildComponent({ key: "t", type: "text", text: "x" }, [], settings), "Say where");
    expectError(buildComponent({ key: "t", type: "text", text: "x", slot: "top", parent: "history_panel" }, [panel], settings), "not both");
    expectError(buildComponent({ key: "l", type: "list", slot: "top", source: "chat.history" }, [], settings), "inside a panel");
    expectError(buildComponent({ key: "l", type: "list", parent: "missing", source: "chat.history" }, [], settings), "no panel called");
    expectError(buildComponent({ key: "t", type: "text", text: "x", slot: "center" }, [], settings), "slot must be one of");
  });

  test("a list can show what Mote remembers, and a button can export the conversation", () => {
    const list = buildComponent({ key: "memory_list", type: "list", parent: "history_panel", source: "memories.all" }, [panel], settings);
    expect(list.ok && list.component.source).toBe("memories.all");
    const button = buildComponent(
      { key: "export_button", type: "button", parent: "history_panel", icon: "square.and.arrow.up", action: { kind: "exportChat", text: "ignored" } },
      [panel],
      settings,
    );
    expect(button.ok && button.component.action).toEqual({ kind: "exportChat" });
  });

  test("a text input defaults to the bottom slot", () => {
    const result = buildComponent({ key: "input", type: "textInput" }, [], settings);
    expect(result.ok && result.component.slot).toBe("bottom");
  });

  test("panels ignore placement and need a title", () => {
    const result = buildComponent({ key: "p", type: "panel", slot: "top", text: "Settings" }, [], settings);
    expect(result.ok && result.component).toEqual({ key: "p", type: "panel", order: 0, text: "Settings" });
    expectError(buildComponent({ key: "p", type: "panel" }, [], settings), "needs a title");
  });

  test("new components go after their siblings; replacing one keeps its place", () => {
    const first: Component = { key: "a", type: "text", slot: "top", order: 0, text: "A" };
    const second: Component = { key: "b", type: "text", slot: "top", order: 1, text: "B" };
    const added = buildComponent({ key: "c", type: "text", slot: "top", text: "C" }, [first, second], settings);
    expect(added.ok && added.component.order).toBe(2);
    const replaced = buildComponent({ key: "a", type: "text", slot: "top", text: "A2" }, [first, second], settings);
    expect(replaced.ok && replaced.component.order).toBe(0);
    const moved = buildComponent({ key: "a", type: "text", slot: "bottom", text: "A" }, [first, second], settings);
    expect(moved.ok && moved.component.order).toBe(0);
  });

  test("a key can't change type, and bad keys or icons are refused", () => {
    expectError(buildComponent({ key: "history_panel", type: "button", slot: "top", label: "x", action: { kind: "closePanel" } }, [panel], settings), "already exists as a panel");
    expectError(buildComponent({ key: "Menu Button", type: "text", slot: "top", text: "x" }, [], settings), "key must start");
    expectError(buildComponent({ key: "b", type: "button", slot: "top", icon: "Hamburger Menu!", action: { kind: "closePanel" } }, [], settings), "not an SF Symbol name");
  });

  test("setSetting actions are checked against the setting", () => {
    const ok = buildComponent(
      { key: "dark", type: "button", slot: "top", icon: "moon", action: { kind: "setSetting", key: "appearance", value: "Dark" } },
      [],
      settings,
    );
    expect(ok.ok && ok.component.action).toEqual({ kind: "setSetting", key: "appearance", value: "dark" });
    const toggle = buildComponent(
      { key: "hf", type: "button", slot: "top", label: "Quiet", action: { kind: "setSetting", key: "handsFree", value: "false" } },
      [],
      settings,
    );
    expect(toggle.ok && toggle.component.action).toEqual({ kind: "setSetting", key: "handsFree", value: false });
    expectError(
      buildComponent({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "setSetting", key: "appearance", value: "purple" } }, [], settings),
      "not an option",
    );
  });

  test("a setting component must name a real setting", () => {
    expectError(buildComponent({ key: "s", type: "setting", slot: "top", settingKey: "volume" }, [], settings), "existing setting");
    const ok = buildComponent({ key: "s", type: "setting", slot: "top", settingKey: "handsFree" }, [], settings);
    expect(ok.ok && ok.component.settingKey).toBe("handsFree");
  });

  test("the screen has a ceiling", () => {
    const full: Component[] = Array.from({ length: 40 }, (_, i) => ({ key: `t${i}`, type: "text", slot: "top", order: i, text: "x" }));
    expectError(buildComponent({ key: "one_more", type: "text", slot: "top", text: "x" }, full, settings), "remove something first");
    // Replacing an existing one is still allowed at the ceiling.
    expect(buildComponent({ key: "t0", type: "text", slot: "top", text: "y" }, full, settings).ok).toBe(true);
  });
});

describe("removal", () => {
  const list: Component = { key: "history_list", type: "list", parent: "history_panel", order: 0, source: "chat.history" };
  const button: Component = { key: "menu_button", type: "button", slot: "topLeading", order: 0, icon: "line.3.horizontal", action: { kind: "openPanel", panel: "history_panel" } };

  test("removing a panel takes its contents and reports buttons left pointing at it", () => {
    const removed = removalSet("history_panel", [panel, list, button]);
    expect(removed).toEqual(["history_panel", "history_list"]);
    expect(danglingButtons(removed, [panel, list, button])).toEqual(["menu_button"]);
  });

  test("removing something that isn't there removes nothing", () => {
    expect(removalSet("ghost", [panel])).toEqual([]);
  });
});

describe("panel styles", () => {
  const build = (input: Record<string, unknown>, existing: Component[] = []) =>
    buildComponent({ key: "menu", type: "panel", text: "Menu", ...input }, existing, settings);

  test("a panel is a sheet unless a drawer is asked for", () => {
    const sheet = build({});
    expect(sheet.ok && sheet.component.style).toBeUndefined();
    const explicit = build({ style: "sheet" });
    expect(explicit.ok && explicit.component.style).toBeUndefined();
    const drawer = build({ style: "drawerLeading" });
    expect(drawer.ok && drawer.component.style).toBe("drawerLeading");
  });

  test("retitling a drawer keeps it a drawer; asking for a sheet turns it back", () => {
    const drawer: Component = { key: "menu", type: "panel", order: 0, text: "Menu", style: "drawerTrailing" };
    const retitled = build({ text: "Everything" }, [drawer]);
    expect(retitled.ok && retitled.component).toMatchObject({ text: "Everything", style: "drawerTrailing" });
    const sheet = build({ style: "sheet" }, [drawer]);
    expect(sheet.ok && sheet.component.style).toBeUndefined();
  });

  test("an unknown style is explained, and only panels carry one", () => {
    const bad = build({ style: "popover" });
    expect(!bad.ok && bad.error).toContain("style must be one of");
    const button = buildComponent(
      { key: "b", type: "button", slot: "top", label: "Go", style: "drawerLeading", action: { kind: "startListening" } },
      [],
      settings,
    );
    expect(button.ok && button.component.style).toBeUndefined();
  });
});
