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
