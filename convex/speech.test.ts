import { describe, expect, test } from "vitest";
// Speech first, then settings: the order the HTTP router loads them in, which
// once left the voice setting without options because the two import each other.
import { MAX_SPEECH_CHARS, speechRequest } from "./speech";
import { BUILTIN_SETTINGS } from "./settings";
import { DEFAULT_VOICE, SYSTEM_VOICE, VOICE_OPTIONS, VOICES } from "./voices";

describe("speech requests", () => {
  test("a sentence is sent in the chosen voice as raw PCM", () => {
    const request = speechRequest("  Hello there.  ", "cedar");
    expect(request).toMatchObject({ ok: true, body: { voice: "cedar", input: "Hello there.", response_format: "pcm" } });
  });

  test("a voice this server doesn't know falls back to the default instead of failing", () => {
    const request = speechRequest("Hello.", "retired-voice");
    expect(request.ok && request.body.voice).toBe(DEFAULT_VOICE);
  });

  test("nothing, too much, and the phone's own voice are all refused", () => {
    expect(speechRequest("   ", DEFAULT_VOICE)).toMatchObject({ ok: false, code: "empty" });
    expect(speechRequest("a".repeat(MAX_SPEECH_CHARS + 1), DEFAULT_VOICE)).toMatchObject({ ok: false, code: "too_long" });
    expect(speechRequest("Hello.", SYSTEM_VOICE)).toMatchObject({ ok: false, code: "system_voice" });
  });
});

describe("the voice setting", () => {
  const setting = BUILTIN_SETTINGS.find((s) => s.key === "voice");

  test("offers every voice plus the phone's own, and defaults to a natural one", () => {
    expect(setting?.options?.map((o) => o.value)).toEqual([...VOICES.map((v) => v.id), SYSTEM_VOICE]);
    expect(setting?.default).toBe(DEFAULT_VOICE);
    expect(VOICE_OPTIONS.some((o) => o.value === DEFAULT_VOICE)).toBe(true);
  });
});
