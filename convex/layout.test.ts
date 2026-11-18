import { describe, expect, test } from "vitest";
import { buildComponent, checkTemplate, danglingButtons, removalSet, resolved, type Component, type ComponentInput } from "./layout";
import type { SettingView } from "./settings";
import { EVERYTHING, type Capability } from "./vocabulary";

const settings: SettingView[] = [
  { key: "appearance", label: "Appearance", kind: "choice", value: "system", custom: false, options: [
    { value: "system", label: "Match the device" },
    { value: "dark", label: "Dark" },
  ] },
  { key: "handsFree", label: "Keep listening", kind: "toggle", value: true, custom: false },
  { key: "assistantName", label: "Name", kind: "text", value: "", custom: false },
  { key: "pages", label: "Pages read", kind: "number", value: 10, min: 0, max: 400, step: 10, custom: true },
  { key: "trip", label: "Trip", kind: "date", value: "2026-12-01T09:00:00-06:00", custom: true },
];

const panel: Component = { key: "history_panel", type: "panel", order: 0, text: "Chat History" };
const section: Component = { key: "general", type: "section", parent: "history_panel", order: 0, text: "General" };
const rowStack: Component = { key: "bar", type: "stack", slot: "bottom", order: 0, look: "row" };

const build = (input: ComponentInput, existing: Component[] = [panel], can?: Capability) => buildComponent(input, existing, settings, can);

function expectError(result: ReturnType<typeof buildComponent>, fragment: string) {
  expect(result.ok).toBe(false);
  if (!result.ok) expect(result.error).toContain(fragment);
}

describe("buildComponent", () => {
  test("a menu button that opens an existing panel", () => {
    expect(build({ key: "menu_button", type: "button", slot: "topLeading", icon: "line.3.horizontal", action: { kind: "open", panel: "history_panel" } })).toEqual({
      ok: true,
      component: { key: "menu_button", type: "button", slot: "topLeading", order: 0, icon: "line.3.horizontal", action: { kind: "open", panel: "history_panel" } },
    });
  });

  test("a button must do something, and its panel must exist first", () => {
    expectError(build({ key: "b", type: "button", slot: "top", label: "Go" }), "needs an action");
    expectError(build({ key: "b", type: "button", slot: "top", label: "Go", action: { kind: "open", panel: "nope" } }), "Create the panel first");
  });

  test("empty strings from the model are treated as absent, and unused fields dropped", () => {
    const result = build({ key: "hello", type: "text", slot: "top", text: "Hi", label: "ignored", icon: "", parent: "" }, []);
    expect(result.ok && result.component).toEqual({ key: "hello", type: "text", slot: "top", order: 0, text: "Hi" });
  });

  test("placement: a slot or a container, never both, and only where the part may go", () => {
    expectError(build({ key: "t", type: "text", text: "x" }, []), "Say where");
    expectError(build({ key: "t", type: "text", text: "x", slot: "top", parent: "history_panel" }), "not both");
    expectError(build({ key: "l", type: "list", slot: "top", source: "chat" }), "can't sit on the canvas");
    expectError(build({ key: "l", type: "list", parent: "missing", source: "chat" }), "no container called");
    expectError(build({ key: "t", type: "text", text: "x", slot: "center" }), "slot must be one of");
    expectError(build({ key: "s", type: "section", parent: "bar" }, [rowStack]), "goes inside a panel, not a stack");
    expectError(build({ key: "gap", type: "spacer", parent: "history_panel" }), "inside a stack");
  });

  test("parts nest: a stack in a slot holds buttons; a section in a panel holds controls", () => {
    expect(build({ key: "bar", type: "stack", slot: "bottom", look: "row" }, []).ok).toBe(true);
    const inBar = build({ key: "go", type: "button", parent: "bar", icon: "clock", action: { kind: "open", panel: "history_panel" } }, [panel, rowStack]);
    expect(inBar.ok && inBar.component.parent).toBe("bar");
    const toggle = build({ key: "listen", type: "toggle", parent: "general", bind: "handsFree" }, [panel, section]);
    expect(toggle.ok && toggle.component).toEqual({ key: "listen", type: "toggle", parent: "general", order: 0, bind: "handsFree" });
  });

  test("nesting has a limit, and nothing sits inside itself", () => {
    const deep: Component[] = [
      panel,
      { key: "s1", type: "section", parent: "history_panel", order: 0 },
      { key: "k1", type: "stack", parent: "s1", order: 0 },
      { key: "k2", type: "stack", parent: "k1", order: 0 },
    ];
    expectError(build({ key: "k3", type: "stack", parent: "k2" }, deep), "nests too deep");
    expectError(build({ key: "k1", type: "stack", parent: "k2" }, deep), "inside itself");
  });

  test("only a button or menu directly in a panel can go in its top bar", () => {
    const bar = build({ key: "share", type: "button", parent: "history_panel", placement: "toolbar", icon: "square.and.arrow.up", action: { kind: "share", source: "chat" } });
    expect(bar.ok && bar.component).toMatchObject({ placement: "toolbar", action: { kind: "share", source: "chat" } });
    expectError(build({ key: "t", type: "text", parent: "history_panel", placement: "toolbar", text: "x" }), "placement toolbar");
    expectError(build({ key: "b", type: "button", parent: "general", placement: "toolbar", label: "x", action: { kind: "close" } }, [panel, section]), "placement toolbar");
  });

  test("a composer defaults to the bottom slot and keeps its photo button when retitled", () => {
    const made = build({ key: "input", type: "composer", attach: true }, []);
    expect(made.ok && made.component).toEqual({ key: "input", type: "composer", slot: "bottom", order: 0, attach: true });
    const retitled = build({ key: "input", type: "composer", text: "Ask anything" }, [made.ok ? made.component : panel]);
    expect(retitled.ok && retitled.component.attach).toBe(true);
  });

  test("panels float and need a title; their look is a sheet unless a drawer is asked for", () => {
    expect(build({ key: "p", type: "panel", slot: "top", text: "Settings" }, []).ok && build({ key: "p", type: "panel", slot: "top", text: "Settings" }, [])).toEqual({
      ok: true,
      component: { key: "p", type: "panel", order: 0, text: "Settings" },
    });
    expectError(build({ key: "p", type: "panel" }, []), "needs a title");
    const drawer = build({ key: "p", type: "panel", text: "Menu", look: "drawerLeading" }, []);
    expect(drawer.ok && drawer.component.look).toBe("drawerLeading");
    const sheet = build({ key: "p", type: "panel", text: "Menu", look: "sheet" }, []);
    expect(sheet.ok && sheet.component.look).toBeUndefined();
    expectError(build({ key: "p", type: "panel", text: "Menu", look: "popover" }, []), "look is one of");
  });

  test("retitling a drawer keeps it a drawer", () => {
    const drawer: Component = { key: "menu", type: "panel", order: 0, text: "Menu", look: "drawerTrailing" };
    const retitled = build({ key: "menu", type: "panel", text: "Everything" }, [drawer]);
    expect(retitled.ok && retitled.component).toMatchObject({ text: "Everything", look: "drawerTrailing" });
  });

  test("new components go after their siblings; replacing one keeps its place", () => {
    const first: Component = { key: "a", type: "text", slot: "top", order: 0, text: "A" };
    const second: Component = { key: "b", type: "text", slot: "top", order: 1, text: "B" };
    const added = build({ key: "c", type: "text", slot: "top", text: "C" }, [first, second]);
    expect(added.ok && added.component.order).toBe(2);
    const replaced = build({ key: "a", type: "text", slot: "top", text: "A2" }, [first, second]);
    expect(replaced.ok && replaced.component.order).toBe(0);
  });

  test("a key can't change type, and bad keys or icons are refused", () => {
    expectError(build({ key: "history_panel", type: "button", slot: "top", label: "x", action: { kind: "close" } }), "already exists as a panel");
    expectError(build({ key: "Menu Button", type: "text", slot: "top", text: "x" }, []), "key must start");
    expectError(build({ key: "b", type: "button", slot: "top", icon: "Hamburger Menu!", action: { kind: "close" } }, []), "not an SF Symbol name");
    expectError(build({ key: "b", type: "widget", slot: "top" }, []), "type must be one of");
  });

  test("the screen has a ceiling", () => {
    const full: Component[] = Array.from({ length: 40 }, (_, i) => ({ key: `t${i}`, type: "text" as const, slot: "top" as const, order: i, text: "x" }));
    expectError(build({ key: "one_more", type: "text", slot: "top", text: "x" }, full), "remove something first");
    expect(build({ key: "t0", type: "text", slot: "top", text: "y" }, full).ok).toBe(true);
  });
});

describe("controls bind to settings of their kind", () => {
  test("each control needs a setting of the right kind", () => {
    expect(build({ key: "s", type: "slider", slot: "top", bind: "pages" }, []).ok).toBe(true);
    expect(build({ key: "s", type: "stepper", slot: "top", bind: "pages" }, []).ok).toBe(true);
    expect(build({ key: "d", type: "datePicker", slot: "top", bind: "trip", look: "dateAndTime" }, []).ok).toBe(true);
    expect(build({ key: "n", type: "textField", slot: "top", bind: "assistantName" }, []).ok).toBe(true);
    expect(build({ key: "p", type: "picker", slot: "top", bind: "appearance", look: "segmented" }, []).ok).toBe(true);
    expectError(build({ key: "s", type: "slider", slot: "top", bind: "handsFree" }, []), "is a toggle setting; this needs a number one");
    expectError(build({ key: "s", type: "toggle", slot: "top", bind: "volume" }, []), "no setting called");
    expectError(build({ key: "s", type: "toggle", slot: "top" }, []), "needs bind");
  });

  test("progress is a fixed value or bound to a number", () => {
    const fixed = build({ key: "p", type: "progress", slot: "top", value: 140 }, []);
    expect(fixed.ok && fixed.component.value).toBe(100);
    const bound = build({ key: "p", type: "progress", slot: "top", bind: "pages", look: "ring" }, []);
    expect(bound.ok && bound.component).toMatchObject({ bind: "pages", look: "ring" });
    expectError(build({ key: "p", type: "progress", slot: "top" }, []), "needs a value");
  });
});

describe("images, menus and text", () => {
  test("an image is a symbol or an https picture", () => {
    expect(build({ key: "i", type: "image", slot: "top", icon: "star" }, []).ok).toBe(true);
    expect(build({ key: "i", type: "image", slot: "top", url: "https://example.com/a.png", label: "A cat" }, []).ok).toBe(true);
    expectError(build({ key: "i", type: "image", slot: "top", url: "http://example.com/a.png" }, []), "https");
    expectError(build({ key: "i", type: "image", slot: "top" }, []), "needs an icon");
  });

  test("a menu needs items, each with a label and an action", () => {
    const menu = build({
      key: "more",
      type: "menu",
      slot: "topTrailing",
      icon: "ellipsis.circle",
      items: [
        { label: "History", icon: "clock", action: { kind: "open", panel: "history_panel" } },
        { label: "Listen", action: { kind: "run", command: "listen" } },
      ],
    });
    expect(menu.ok && menu.component.items).toEqual([
      { label: "History", icon: "clock", action: { kind: "open", panel: "history_panel" } },
      { label: "Listen", action: { kind: "run", command: "listen" } },
    ]);
    expectError(build({ key: "more", type: "menu", slot: "top", icon: "ellipsis" }), "needs items");
    expectError(build({ key: "more", type: "menu", slot: "top", icon: "ellipsis", items: [{ label: "x" }] }), "Menu item \"x\"");
  });

  test("text has a style", () => {
    const title = build({ key: "t", type: "text", slot: "top", text: "Hello", look: "title" }, []);
    expect(title.ok && title.component.look).toBe("title");
    const body = build({ key: "t", type: "text", slot: "top", text: "Hello", look: "body" }, []);
    expect(body.ok && body.component.look).toBeUndefined();
  });
});

describe("actions", () => {
  test("set is checked against the setting", () => {
    const ok = build({ key: "dark", type: "button", slot: "top", icon: "moon", action: { kind: "set", key: "appearance", value: "Dark" } }, []);
    expect(ok.ok && ok.component.action).toEqual({ kind: "set", key: "appearance", value: "dark" });
    const toggle = build({ key: "hf", type: "button", slot: "top", label: "Quiet", action: { kind: "set", key: "handsFree", value: "false" } }, []);
    expect(toggle.ok && toggle.component.action).toEqual({ kind: "set", key: "handsFree", value: false });
    const number = build({ key: "n", type: "button", slot: "top", label: "Ten", action: { kind: "set", key: "pages", value: "10" } }, []);
    expect(number.ok && number.component.action).toEqual({ kind: "set", key: "pages", value: 10 });
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "set", key: "appearance", value: "purple" } }, []), "not an option");
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "set", key: "pages", value: "900" } }, []), "goes from 0 to 400");
  });

  test("share takes a source or words", () => {
    const chat = build({ key: "x", type: "button", slot: "top", icon: "square.and.arrow.up", action: { kind: "share", source: "chat" } }, []);
    expect(chat.ok && chat.component.action).toEqual({ kind: "share", source: "chat" });
    const words = build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "share", text: " Hello " } }, []);
    expect(words.ok && words.component.action).toEqual({ kind: "share", text: "Hello" });
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "share" } }, []), "share needs");
  });

  test("run names a command and its args", () => {
    const camera = build({ key: "cam", type: "button", slot: "bottomTrailing", icon: "camera", action: { kind: "run", command: "photo.send", args: { from: "camera", text: " What is this? " } } }, []);
    expect(camera.ok && camera.component.action).toEqual({ kind: "run", command: "photo.send", args: { from: "camera", text: "What is this?" } });
    const bare = build({ key: "see", type: "button", slot: "top", label: "Share Screen", action: { kind: "run", command: "screen.share" } }, []);
    expect(bare.ok && bare.component.action).toEqual({ kind: "run", command: "screen.share" });
    expectError(build({ key: "cam", type: "button", slot: "top", icon: "camera", action: { kind: "run", command: "photo.send", args: { from: "telescope" } } }, []), "camera or library");
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "run", command: "listen", args: { loud: "yes" } } }, []), "takes no args");
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "run", command: "memory.forget" } }, []), "needs args.id");
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "run", command: "launch.rocket" } }, []), "run needs action.command");
  });

  test("any action can ask first", () => {
    const clear = build({ key: "x", type: "button", slot: "top", label: "Stop", action: { kind: "run", command: "screen.share", confirm: "Stop sharing?" } }, []);
    expect(clear.ok && clear.component.action).toEqual({ kind: "run", command: "screen.share", confirm: "Stop sharing?" });
  });

  test("{field} references only work in a list's rows", () => {
    expectError(build({ key: "x", type: "button", slot: "top", label: "x", action: { kind: "say", text: "Tell me about {title}" } }, []), "only a list's rows");
  });
});

describe("lists", () => {
  test("a list takes its source's look and rows unless told otherwise", () => {
    const list = build({ key: "memory_list", type: "list", parent: "history_panel", source: "memories" });
    expect(list.ok && list.component).toEqual({ key: "memory_list", type: "list", parent: "history_panel", order: 0, source: "memories" });
    expect(list.ok && resolved(list.component)).toMatchObject({
      look: "rows",
      row: { title: "{text}" },
      swipe: [{ label: "Forget", destructive: true, action: { kind: "run", command: "memory.forget", args: { id: "{id}" } } }],
    });
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "photos" }), "needs a source");
  });

  test("a row template and its actions may use the source's fields", () => {
    const list = build({
      key: "agenda",
      type: "list",
      parent: "history_panel",
      source: "calendar",
      range: { days: 7 },
      row: { title: "{title}", subtitle: "{start|when} at {location}" },
      tap: { kind: "say", text: "Tell me about {title}" },
      swipe: [{ label: "Ask", action: { kind: "say", text: "What should I bring to {title}?" } }],
    });
    expect(list.ok && list.component.row).toEqual({ title: "{title}", subtitle: "{start|when} at {location}" });
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "memories", row: { title: "{title}" } }), "isn't a field");
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "calendar", row: { title: "{start|yesterday}" } }), "format");
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "memories", row: { subtitle: "{at|date}" } }), "needs a title");
  });

  test("a look needs the fields it draws", () => {
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "memories", look: "messages" }), "needs speaker");
    const rows = build({ key: "l", type: "list", parent: "history_panel", source: "chat", look: "rows", row: { title: "{text}", subtitle: "{speaker}" } });
    expect(rows.ok && rows.component.look).toBe("rows");
  });

  test("a list can sit in a section", () => {
    expect(build({ key: "l", type: "list", parent: "general", source: "settings" }, [panel, section]).ok).toBe(true);
  });
});

describe("what the app can draw", () => {
  const old: Capability = { parts: ["panel", "button", "list", "text", "composer", "toggle", "picker", "textField"], sources: ["chat", "settings"], commands: ["listen"] };

  test("a part, source or command the app lacks is refused with a reason to give", () => {
    expectError(build({ key: "s", type: "slider", slot: "top", bind: "pages" }, [], old), "needs an app update");
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "memories" }, [panel], old), "needs an app update");
    expectError(build({ key: "b", type: "button", slot: "top", icon: "camera", action: { kind: "run", command: "photo.send" } }, [], old), "needs an app update");
    expect(build({ key: "b", type: "button", slot: "top", icon: "mic", action: { kind: "run", command: "listen" } }, [], old).ok).toBe(true);
    expect(build({ key: "s", type: "slider", slot: "top", bind: "pages" }, [], EVERYTHING).ok).toBe(true);
  });
});

describe("templates", () => {
  test("references are checked against the fields and formats", () => {
    const fields = { title: "text", start: "date" } as const;
    expect(checkTemplate("{title} at {start|time}", fields, "row.title").ok).toBe(true);
    expect(checkTemplate("plain words", undefined, "x").ok).toBe(true);
    expect(checkTemplate("{nope}", fields, "x").ok).toBe(false);
  });
});

describe("removal", () => {
  const list: Component = { key: "history_list", type: "list", parent: "history_panel", order: 0, source: "chat" };
  const button: Component = { key: "menu_button", type: "button", slot: "topLeading", order: 0, icon: "line.3.horizontal", action: { kind: "open", panel: "history_panel" } };
  const menu: Component = {
    key: "more",
    type: "menu",
    slot: "top",
    order: 0,
    icon: "ellipsis",
    items: [{ label: "History", action: { kind: "open", panel: "history_panel" } }],
  };
  const inner: Component = { key: "inner", type: "toggle", parent: "general", order: 0, bind: "handsFree" };

  test("removing a panel takes everything inside it, at any depth, and names what pointed at it", () => {
    const all = [panel, section, inner, list, button, menu];
    const removed = removalSet("history_panel", all);
    expect(removed.sort()).toEqual(["general", "history_list", "history_panel", "inner"]);
    expect(danglingButtons(removed, all).sort()).toEqual(["menu_button", "more"]);
  });

  test("removing something that isn't there removes nothing", () => {
    expect(removalSet("ghost", [panel])).toEqual([]);
  });
});

describe("a toggle drawn as an icon button (issue #2)", () => {
  test("it flips a toggle setting and shows one symbol for on and another for off", () => {
    const mute = build({ key: "sound", type: "toggle", slot: "topTrailing", bind: "handsFree", look: "button", icon: "speaker.wave.2.fill", iconOff: "speaker.slash.fill" }, []);
    expect(mute.ok && mute.component).toEqual({
      key: "sound",
      type: "toggle",
      slot: "topTrailing",
      order: 0,
      bind: "handsFree",
      look: "button",
      icon: "speaker.wave.2.fill",
      iconOff: "speaker.slash.fill",
    });
  });

  test("it needs a symbol; a plain switch ignores them", () => {
    expectError(build({ key: "sound", type: "toggle", slot: "top", bind: "handsFree", look: "button" }, []), "needs an icon");
    const plain = build({ key: "sound", type: "toggle", slot: "top", bind: "handsFree", icon: "star" }, []);
    expect(plain.ok && plain.component).toEqual({ key: "sound", type: "toggle", slot: "top", order: 0, bind: "handsFree" });
    expectError(build({ key: "sound", type: "toggle", slot: "top", bind: "handsFree", look: "button", icon: "star", iconOff: "Not A Symbol" }, []), "not an SF Symbol");
  });
});

describe("permissions with switches", () => {
  test("a list of permissions comes with a switch on each row that asks or opens Settings", () => {
    const list = build({ key: "access", type: "list", parent: "history_panel", source: "permissions" });
    expect(list.ok && resolved(list.component)).toMatchObject({
      row: { icon: "{icon}", title: "{title}", subtitle: "{status}", toggle: "{allowed}" },
      tap: { kind: "run", command: "permission.request", args: { id: "{id}" } },
    });
  });

  test("any row can show a switch for a yes/no field", () => {
    const models = build({ key: "m", type: "list", parent: "history_panel", source: "models", row: { title: "{label}", toggle: "{selected}" } });
    expect(models.ok && models.component.row).toEqual({ title: "{label}", toggle: "{selected}" });
    expectError(build({ key: "m", type: "list", parent: "history_panel", source: "models", row: { title: "{label}", toggle: "{nope}" } }), "isn't a field");
  });
});

describe("parts that change on a wide screen (issue #9)", () => {
  test("a corner button can move into the side column, a row can become a column, and a part can hide", () => {
    const moved = build({ key: "s", type: "button", slot: "topTrailing", icon: "gearshape", action: { kind: "close" }, wide: { slot: "trailing" } }, []);
    expect(moved.ok && moved.component.wide).toEqual({ slot: "trailing" });
    const stack = build({ key: "bar", type: "stack", slot: "topTrailing", wide: { slot: "trailing", look: "column" } }, []);
    expect(stack.ok && stack.component.wide).toEqual({ slot: "trailing", look: "column" });
    const hidden = build({ key: "cam", type: "button", slot: "bottomTrailing", icon: "camera", action: { kind: "close" }, wide: { hidden: true } }, []);
    expect(hidden.ok && hidden.component.wide).toEqual({ hidden: true });
    const nothing = build({ key: "t", type: "text", slot: "top", text: "x", wide: {} }, []);
    expect(nothing.ok && nothing.component.wide).toBeUndefined();
  });

  test("what doesn't fit is explained", () => {
    expectError(build({ key: "s", type: "button", slot: "top", label: "x", action: { kind: "close" }, wide: { slot: "middle" } }, []), "wide.slot must be one of");
    expectError(build({ key: "s", type: "stack", slot: "top", wide: { look: "grid" } }, []), "wide.look is one of");
    expectError(build({ key: "t", type: "text", parent: "history_panel", text: "x", wide: { slot: "top" } }), "sits in a container");
  });
});

describe("calendars and temporary panels (issues #11, #15)", () => {
  test("a calendar list takes a range of days, and a calendar look", () => {
    const week = build({ key: "week", type: "list", parent: "history_panel", source: "calendar", look: "calendar", range: { from: "2026-11-16", days: 7 } });
    expect(week.ok && week.component).toMatchObject({ source: "calendar", look: "calendar", range: { from: "2026-11-16", days: 7 } });
    const today = build({ key: "today", type: "list", parent: "history_panel", source: "calendar" });
    expect(today.ok && today.component.range).toBeUndefined();
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "calendar", range: { days: 90 } }), "1 to 62");
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "calendar", range: { from: "next friday", days: 1 } }), "YYYY-MM-DD");
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "memories", range: { days: 3 } }), "doesn't take a range");
  });

  test("a calendar's rows leave the day to its headings", () => {
    const week = build({ key: "week", type: "list", parent: "history_panel", source: "calendar", look: "calendar", range: { days: 7 } });
    expect(week.ok && resolved(week.component).row).toEqual({ title: "{title}", subtitle: "{start|time} – {end|time}", tint: "{color}" });
    const plain = build({ key: "today", type: "list", parent: "history_panel", source: "calendar" });
    expect(plain.ok && resolved(plain.component).row?.subtitle).toContain("{start|day}");
  });

  test("the calendar look needs dated rows", () => {
    expectError(build({ key: "l", type: "list", parent: "history_panel", source: "memories", look: "calendar" }), "needs start");
  });

  test("a panel can be temporary", () => {
    const shown = build({ key: "friday", type: "panel", text: "Friday", temporary: true }, []);
    expect(shown.ok && shown.component.temporary).toBe(true);
    const lasting = build({ key: "friday", type: "panel", text: "Friday" }, []);
    expect(lasting.ok && lasting.component.temporary).toBeUndefined();
  });
});

describe("the timeline look", () => {
  test("rows sit on a timeline by a date field, by default start and end", () => {
    const day = build({ key: "day", type: "list", parent: "history_panel", source: "calendar", look: "timeline" });
    expect(day.ok && resolved(day.component)).toMatchObject({ look: "timeline", row: { at: "{start}", until: "{end}", tint: "{color}" } });
    const reminders = build({ key: "r", type: "list", parent: "history_panel", source: "reminders", look: "timeline", row: { title: "{title}", at: "{due}" } });
    expect(reminders.ok && reminders.component.row).toEqual({ title: "{title}", at: "{due}" });
  });

  test("at and until must each be one date field", () => {
    expectError(build({ key: "r", type: "list", parent: "history_panel", source: "reminders", look: "timeline", row: { title: "{title}", at: "{title}" } }), "one date field");
    expectError(build({ key: "r", type: "list", parent: "history_panel", source: "reminders", look: "timeline", row: { title: "{title}", at: "at {due}" } }), "one date field");
  });
});
