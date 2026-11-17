import { describe, expect, test } from "vitest";
import { ASK_TOOL, callInstructions, tokenIn } from "./realtime";

describe("live calls", () => {
  test("the client key is found wherever a provider puts it", () => {
    expect(tokenIn({ value: "ek_1234567890abcdef" })).toBe("ek_1234567890abcdef");
    expect(tokenIn({ client_secret: { value: "xai-abcdefghijklmnop" } })).toBe("xai-abcdefghijklmnop");
    expect(tokenIn({ token: "tok_abcdefghijkl" })).toBe("tok_abcdefghijkl");
    expect(tokenIn({ error: "nope" })).toBeNull();
    expect(tokenIn(null)).toBeNull();
  });

  test("the voice is told who it is, to hand Mote's work to ask_mote, and what it remembers", () => {
    const text = callInstructions("Pip", "- They play the drums.", "Tuesday 3:00 PM");
    expect(text).toContain("You are Pip");
    expect(text).toContain("ask_mote");
    expect(text).toContain("They play the drums");
    expect(text).toContain("Tuesday 3:00 PM");
    expect(callInstructions(null, "Nothing yet.", undefined)).not.toContain("Now, on their phone");
    expect(ASK_TOOL.parameters.required).toEqual(["request"]);
  });
});
