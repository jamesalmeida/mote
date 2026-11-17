import { describe, expect, test } from "vitest";
import { screenNote } from "./turns";

describe("what the model is told about screen sharing", () => {
  test("off means go and ask for it, not trust the conversation", () => {
    const note = screenNote(false);
    expect(note).toContain("Screen sharing now: off");
    expect(note).toContain("whatever earlier messages show");
    expect(note).toContain("share_screen");
  });

  test("a build that doesn't say is treated as off: it would have sent a picture", () => {
    expect(screenNote(undefined)).toBe(screenNote(false));
  });

  test("on with no picture is a missed picture, not a reason to show the sheet", () => {
    const note = screenNote(true);
    expect(note).toContain("Screen sharing now: on");
    expect(note).not.toContain("share_screen");
  });
});

describe("which instructions and tools a turn gets", () => {
  const routing = (groups: Record<string, number>) => ({ status: "ok" as const, ms: 60, groups, memories: {} });

  test("with every tool on, every section goes and nothing is said to be held back", async () => {
    const { instructionsFor } = await import("./turns");
    const all = instructionsFor(null);
    for (const heading of ["Changing the screen.", "Settings. Every setting", "Timers and alarms.", "Searching the web.", "Routines."]) expect(all).toContain(heading);
    expect(all).not.toContain("Held back this turn");
  });

  test("with Jev picking, only the picked groups' sections go, and the rest are named", async () => {
    const { instructionsFor } = await import("./turns");
    const some = instructionsFor(["timers"]);
    expect(some).toContain("Timers and alarms.");
    expect(some).not.toContain("Changing the screen.");
    expect(some).toContain("Held back this turn");
    expect(some).toContain("canvas (to change what is on the app's own screen");
    expect(some.length).toBeLessThan(instructionsFor(null).length / 2);
  });

  test("the screen group comes along while the screen is being shared", async () => {
    const { startingGroups } = await import("./turns");
    expect(startingGroups(routing({ web: 0.9 }), "app", false)).toEqual(["web"]);
    expect(startingGroups(routing({ web: 0.9 }), "screen", undefined).sort()).toEqual(["screen", "web"]);
    expect(startingGroups(routing({}), "app", true)).toEqual(["screen"]);
  });

  test("a step's tools are the started and loaded groups', and load_abilities", async () => {
    const { activeToolNames, heldBack, toolsFor } = await import("./turns");
    const tools = { ...toolsFor("install" as never, 0, "app"), load_abilities: {} as never, notion__search: {} as never };
    const loaded = new Set<"calendar">();
    const first = activeToolNames(tools, ["timers"], loaded);
    expect(first.sort()).toEqual(["cancel_timer_or_alarm", "get_timers_and_alarms", "load_abilities", "set_alarm", "start_timer"]);
    loaded.add("calendar");
    expect(activeToolNames(tools, ["timers"], loaded)).toContain("get_calendar_events");
    expect(heldBack(["timers"], false)).not.toContain("connections");
    expect(heldBack(["timers"], true)).toContain("connections");
    expect(heldBack(["timers"], false)).not.toContain("timers");
  });
});
