import { HOUR, MINUTE, RateLimiter } from "@convex-dev/rate-limiter";
import { ConvexError, v } from "convex/values";
import { components, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalQuery, type ActionCtx } from "./_generated/server";
import { hashToken } from "./identity";
import { loadSettings } from "./settings";
import { DEFAULT_VOICE, SYSTEM_VOICE, VOICES } from "./voices";

/**
 * Mote's voice. The app sends one sentence at a time to `POST /speak` and
 * plays the audio as it streams back, so speech starts before the sentence
 * has finished being synthesized. The voices themselves are listed in
 * `voices.ts`.
 */
const TTS_MODEL = "gpt-4o-mini-tts";
/** Raw 16-bit little-endian mono PCM at this rate: no container, so playback can start on the first bytes. */
export const SAMPLE_RATE = 24_000;
/** One request is one sentence or short paragraph. */
export const MAX_SPEECH_CHARS = 1_200;
const SPEECH_TIMEOUT_MS = 30_000;

const STYLE =
  "Speak like a warm, relaxed person talking with a friend: natural pacing, gentle intonation, never announcer-like or robotic.";

/**
 * Spend guard, like the one on turns. A reply is several sentences, so the
 * per-install bucket is roomier than the turn limit; the global ceiling holds
 * regardless of how many installs appear.
 */
const limiter = new RateLimiter(components.rateLimiter, {
  speechPerInstall: { kind: "token bucket", rate: 120, period: MINUTE, capacity: 60 },
  speechGlobal: { kind: "fixed window", rate: 6_000, period: HOUR },
});

/** Who is asking, and which voice they chose. Null if this app has never taken a turn. */
export const speaker = internalQuery({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }): Promise<{ installId: Id<"installs">; voice: string } | null> => {
    const install = await ctx.db
      .query("installs")
      .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
      .unique();
    if (!install) return null;
    const chosen = (await loadSettings(ctx, install._id)).find((s) => s.key === "voice")?.value;
    return { installId: install._id, voice: typeof chosen === "string" ? chosen : DEFAULT_VOICE };
  },
});

/** What to send the synthesizer, or why not. Pure, so it can be tested without a network. */
export function speechRequest(
  text: string,
  voice: string,
): { ok: true; body: Record<string, unknown> } | { ok: false; code: string; message: string } {
  const input = text.trim();
  if (!input) return { ok: false, code: "empty", message: "Nothing to say." };
  if (input.length > MAX_SPEECH_CHARS) return { ok: false, code: "too_long", message: "That is too much to say at once." };
  if (voice === SYSTEM_VOICE) {
    return { ok: false, code: "system_voice", message: "This install uses the phone's built-in voice." };
  }
  const known = VOICES.some((candidate) => candidate.id === voice);
  return {
    ok: true,
    body: {
      model: TTS_MODEL,
      voice: known ? voice : DEFAULT_VOICE,
      input,
      instructions: STYLE,
      response_format: "pcm",
    },
  };
}

/**
 * Start synthesizing `text` in the install's voice and return the provider's
 * audio stream. Throws `ConvexError` with a `code` for anything refused.
 */
export async function synthesize(
  ctx: ActionCtx,
  args: { installToken: string; text: string },
): Promise<ReadableStream<Uint8Array>> {
  const who = await ctx.runQuery(internal.speech.speaker, { tokenHash: await hashToken(args.installToken) });
  if (!who) throw new ConvexError({ code: "no_install", message: "Talk to Mote once first." });

  const request = speechRequest(args.text, who.voice);
  if (!request.ok) throw new ConvexError({ code: request.code, message: request.message });

  const perInstall = await limiter.limit(ctx, "speechPerInstall", { key: who.installId });
  const global = perInstall.ok ? await limiter.limit(ctx, "speechGlobal") : perInstall;
  if (!perInstall.ok || !global.ok) {
    throw new ConvexError({ code: "rate_limited", message: "Too much speech at once. Try again in a moment." });
  }

  const key = process.env.OPENAI_API_KEY;
  if (!key) throw new ConvexError({ code: "unavailable", message: "The voice service isn't set up." });

  let upstream: Response;
  try {
    upstream = await fetch("https://api.openai.com/v1/audio/speech", {
      method: "POST",
      headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify(request.body),
      signal: AbortSignal.timeout(SPEECH_TIMEOUT_MS),
    });
  } catch (error) {
    console.error("speech request failed", error);
    throw new ConvexError({ code: "unavailable", message: "The voice service didn't answer." });
  }
  if (!upstream.ok || !upstream.body) {
    console.error("speech refused", upstream.status, (await upstream.text().catch(() => "")).slice(0, 300));
    throw new ConvexError({ code: "unavailable", message: "The voice service refused the request." });
  }
  return upstream.body;
}
