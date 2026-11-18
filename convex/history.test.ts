import { describe, expect, test } from "vitest";
import { attachShown } from "./history";

describe("what was shown with an answer", () => {
  const messages = [
    { id: "q1", role: "user" as const, at: 1_000, text: "what's on this week" },
    { id: "a1", role: "assistant" as const, at: 5_000, text: "Just Thanksgiving." },
    { id: "q2", role: "user" as const, at: 9_000, text: "and December?" },
    { id: "a2", role: "assistant" as const, at: 14_000, text: "Nothing yet." },
  ];

  test("goes with the first answer made after it", () => {
    const listed = attachShown(messages, [
      { id: "s1", title: "Week of November 24", at: 3_000 },
      { id: "s2", title: "December", at: 12_000 },
    ]);
    expect(listed.find((m) => m.id === "a1")?.shown).toEqual([{ id: "s1", title: "Week of November 24" }]);
    expect(listed.find((m) => m.id === "a2")?.shown).toEqual([{ id: "s2", title: "December" }]);
    expect(listed.find((m) => m.id === "q1")?.shown).toBeUndefined();
  });

  test("something shown after the last answer waits for the next one", () => {
    expect(attachShown(messages, [{ id: "s3", title: "Later", at: 20_000 }]).some((m) => m.shown)).toBe(false);
  });
});
