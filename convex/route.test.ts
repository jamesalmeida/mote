import { describe, expect, test, vi } from "vitest";
import type { Id } from "./_generated/dataModel";
import { ask, compare, groupOf, picked, TOOL_GROUPS, type Routing } from "./route";
import { toolsFor } from "./turns";

const routing = (groups: Routing["groups"]): Routing => ({ status: "ok", ms: 60, groups, memories: {} });

describe("tool groups", () => {
  test("every tool Mote has belongs to exactly one group", () => {
    // With somewhere for requests to go, so the tool that files them is among them.
    vi.stubEnv("REQUESTS_REPO", "someone/somewhere");
    vi.stubEnv("REQUESTS_GITHUB_TOKEN", "token");
    const tools = Object.keys(toolsFor("install" as Id<"installs">, 0, "app"));
    expect(tools.filter((tool) => groupOf(tool) === null)).toEqual([]);
    const grouped = Object.values(TOOL_GROUPS).flatMap((group) => [...group.tools]);
    expect(new Set(grouped).size).toBe(grouped.length);
    expect(grouped.filter((tool) => !tools.includes(tool))).toEqual([]);
    vi.unstubAllEnvs();
    expect(Object.keys(toolsFor("install" as Id<"installs">, 0, "app"))).not.toContain("request_feature");
  });

  test("a connected service's tools are their own group", () => {
    expect(groupOf("notion__search")).toBe("connections");
    expect(groupOf("no_such_tool")).toBeNull();
  });
});

describe("what Jev picked against what the turn used", () => {
  test("a group counts as picked from a low bar, surest first", () => {
    expect(picked(routing({ timers: 0.93, canvas: 0.21, web: 0.19 }))).toEqual(["timers", "canvas"]);
  });

  test("a used group Jev left out is a miss", () => {
    const result = compare(routing({ timers: 0.9, calendar: 0.05 }), ["start_timer", "get_calendar_events", "get_calendars"]);
    expect(result.used.sort()).toEqual(["calendar", "timers"]);
    expect(result.missed).toEqual(["calendar"]);
  });

  test("a turn that only talked used nothing and missed nothing", () => {
    expect(compare(routing({ web: 0.4 }), [])).toEqual({ picked: ["web"], used: [], missed: [] });
  });
});

describe("asking Jev", () => {
  test("with no key it says so and has no opinions, rather than failing the turn", async () => {
    const before = process.env.TYPESAFE_API_KEY;
    delete process.env.TYPESAFE_API_KEY;
    try {
      const result = await ask({ message: "hello", memories: [], hasConnections: false });
      expect(result.status).toBe("no_key");
      expect(result.groups).toEqual({});
      expect(result.memories).toBeNull();
    } finally {
      if (before !== undefined) process.env.TYPESAFE_API_KEY = before;
    }
  });
});

describe("comparing the two routing modes", () => {
  test("each mode's turns are summed up in medians", async () => {
    const { summary } = await import("./route");
    const figures = summary([
      { inputTokens: 9_000, outputTokens: 40, firstTextMs: 900, totalMs: 1_500 },
      { inputTokens: 3_000, outputTokens: 60, firstTextMs: 700, totalMs: 1_100, started: ["canvas"], loaded: [] },
      { inputTokens: 4_000, outputTokens: 50, firstTextMs: 800, totalMs: 2_000, started: ["web", "memory"], loaded: ["calendar"] },
    ]);
    expect(figures).toMatchObject({ turns: 3, inputTokensMedian: 4_000, firstTextMsMedian: 800, groupsStartedPerTurn: 1.5, turnsThatLoadedMore: 1 });
  });
});
