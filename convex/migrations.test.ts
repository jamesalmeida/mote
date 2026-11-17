import { describe, expect, test } from "vitest";
import { convertScreen } from "./migrations";
import { buildComponent, type Component } from "./layout";
import type { SettingView } from "./settings";

describe("converting a screen from the first vocabulary", () => {
  // The production home screen before the conversion, plus one of each kind.
  const old = [
    { key: "settings_button", type: "button", slot: "topTrailing", order: 0, icon: "gearshape", action: { kind: "openPanel", panel: "settings_panel" } },
    { key: "settings_panel", type: "panel", order: 0, text: "Settings" },
    { key: "settings_list", type: "list", parent: "settings_panel", order: 0, source: "settings.all" },
    { key: "permissions_note", type: "text", parent: "settings_panel", order: 1, text: "Allow access in Settings." },
    { key: "history_button", type: "button", slot: "bottom", order: 0, icon: "clock", action: { kind: "openPanel", panel: "history_panel" } },
    { key: "history_panel", type: "panel", order: 0, text: "History", style: "drawerLeading" },
    { key: "history_list", type: "list", parent: "history_panel", order: 0, source: "chat.history" },
    { key: "export_button", type: "button", parent: "history_panel", order: 1, icon: "square.and.arrow.up", action: { kind: "exportChat" } },
    { key: "sound_toggle", type: "setting", slot: "topTrailing", order: 1, settingKey: "speakReplies" },
    { key: "message_input", type: "textInput", slot: "bottom", order: 1, attach: true },
    { key: "camera", type: "button", slot: "bottomTrailing", order: 0, icon: "camera", action: { kind: "sendImage", from: "camera" } },
    { key: "mystery", type: "hologram", slot: "top", order: 0 },
  ];

  test("each part becomes its general form, and what can't be converted is named", () => {
    const { components, dropped } = convertScreen(old, { speakReplies: "toggle" });
    const byKey = Object.fromEntries(components.map((c) => [c.key, c]));
    expect(byKey.settings_button.action).toEqual({ kind: "open", panel: "settings_panel" });
    expect(byKey.settings_list.source).toBe("settings");
    expect(byKey.history_panel.look).toBe("drawerLeading");
    expect(byKey.history_list.source).toBe("chat");
    expect(byKey.export_button).toMatchObject({ placement: "toolbar", action: { kind: "share", source: "chat" } });
    expect(byKey.sound_toggle).toEqual({ key: "sound_toggle", type: "toggle", slot: "topTrailing", order: 1, bind: "speakReplies" });
    expect(byKey.message_input).toEqual({ key: "message_input", type: "composer", slot: "bottom", order: 1, attach: true });
    expect(byKey.camera.action).toEqual({ kind: "run", command: "photo.send", args: { from: "camera" } });
    expect(dropped).toEqual(["mystery"]);
  });

  test("what comes out passes the new rules unchanged", () => {
    const { components } = convertScreen(old, { speakReplies: "toggle" });
    const settings: SettingView[] = [{ key: "speakReplies", label: "Speak", kind: "toggle", value: true, custom: false }];
    // Panels first, the way they were built.
    const ordered = [...components].sort((a, b) => (a.type === "panel" ? -1 : 0) - (b.type === "panel" ? -1 : 0));
    const built: Component[] = [];
    for (const component of ordered) {
      const result = buildComponent(component, built, settings);
      expect(result, component.key).toMatchObject({ ok: true });
      if (result.ok) {
        expect(result.component).toEqual(component);
        built.push(result.component);
      }
    }
  });
});
