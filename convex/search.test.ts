import { describe, expect, test } from "vitest";
import { MAX_QUERY_CHARS, searchQuery, searchWeb } from "./search";

describe("web search", () => {
  test("a question is tidied before it is sent", () => {
    expect(searchQuery("  current weather\n in   Chicago ")).toEqual({ ok: true, query: "current weather in Chicago" });
  });

  test("nothing and too much are refused with a reason the model can relay", () => {
    expect(searchQuery("   ")).toMatchObject({ ok: false });
    expect(searchQuery("a".repeat(MAX_QUERY_CHARS + 1))).toMatchObject({ ok: false });
  });

  test("a refused question never reaches the network", async () => {
    expect(await searchWeb("")).toEqual({ ok: false, error: "Nothing to search for." });
  });
});
