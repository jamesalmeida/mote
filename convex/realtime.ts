import { saveMessages } from "@convex-dev/agent";
import { ConvexError, v } from "convex/values";
import { components, internal } from "./_generated/api";
import { action, internalQuery, type ActionCtx } from "./_generated/server";
import { hashToken, threadOf } from "./identity";
import type { CanvasState } from "./canvas";
import { choose, describe as describeMemories, type Memory } from "./memories";

/**
 * Speech to speech: a live call with a realtime voice model, instead of
 * speech recognition → text model → voice. Issue #10, part C.
 *
 * OpenAI's Realtime API and xAI's Grok Voice speak the same event protocol
 * over a WebSocket, so the app has one client and this file says which
 * provider, with which key and which session. Provider keys never reach the
 * phone: the app gets a short-lived client key minted here for one call.
 *
 * The voice model holds the conversation, as the assistant itself. Anything
 * that needs the assistant's abilities (the screen, settings, calendar,
 * memory, the web...) goes through its one tool, `act`, which the app sends
 * to `turns:fromCall`: a normal turn on the person's chosen model with every
 * tool, answering in the first person. To the person there is one assistant
 * (issues #12, #13): the voice never speaks of Mote, a tool or a hand-off.
 */

export type Provider = "openai" | "grok";

const AUDIO = { type: "audio/pcm", rate: 24_000 };

export const ACT_TOOL = {
  type: "function",
  name: "act",
  description:
    "Use your abilities: change or show anything on the app's screen, change settings, read and change the calendar and reminders, set timers, alarms and routines, remember or forget things, find where they are, look things up on the web, and use their connected services. Returns, in the first person, what you did or found.",
  parameters: {
    type: "object",
    properties: { request: { type: "string", description: "What they asked, in their words, with every detail they gave." } },
    required: ["request"],
  },
};

const PROVIDERS = {
  openai: {
    key: "OPENAI_API_KEY",
    model: () => process.env.OPENAI_REALTIME_MODEL?.trim() || "gpt-realtime-2.1",
    voice: "marin",
    url: (model: string) => `wss://api.openai.com/v1/realtime?model=${encodeURIComponent(model)}`,
    mint: (model: string, voice: string) => ({
      url: "https://api.openai.com/v1/realtime/client_secrets",
      body: { session: { type: "realtime", model, audio: { output: { voice } } } },
    }),
    protocols: (token: string) => ["realtime", `openai-insecure-api-key.${token}`],
    session: (instructions: string, voice: string) => ({
      type: "realtime",
      instructions,
      audio: {
        input: { format: AUDIO, turn_detection: { type: "semantic_vad" }, transcription: { model: "gpt-4o-mini-transcribe" } },
        output: { format: AUDIO, voice },
      },
      tools: [ACT_TOOL],
      tool_choice: "auto",
    }),
  },
  grok: {
    key: "XAI_API_KEY",
    model: () => process.env.XAI_REALTIME_MODEL?.trim() || "grok-voice-latest",
    voice: "eve",
    url: (model: string) => `wss://api.x.ai/v1/realtime?model=${encodeURIComponent(model)}`,
    mint: () => ({ url: "https://api.x.ai/v1/realtime/client_secrets", body: { expires_after: { seconds: 600 } } }),
    protocols: (token: string) => [`xai-client-secret.${token}`],
    session: (instructions: string, voice: string) => ({
      voice,
      instructions,
      turn_detection: { type: "server_vad" },
      audio: { input: { format: AUDIO, transcription: { model: "grok-transcribe" } }, output: { format: AUDIO } },
      tools: [ACT_TOOL],
    }),
  },
} as const;

/** The client key in a provider's answer, wherever that provider puts it. Pure. */
export function tokenIn(body: unknown): string | null {
  if (typeof body !== "object" || body === null) return null;
  const answer = body as Record<string, unknown>;
  const nested = answer.client_secret as Record<string, unknown> | undefined;
  const candidates = [answer.value, nested?.value, answer.token, answer.secret, answer.client_secret];
  const found = candidates.find((value): value is string => typeof value === "string" && value.length > 10);
  return found ?? null;
}

/** What the voice model is told. Pure. */
export function callInstructions(name: string | null, remembered: string, now: string | undefined): string {
  return [
    `You are ${name ?? "the assistant"} inside Mote, an iPhone and iPad app, talking with the person on a live voice call. ${name ? `${name} is your name; ` : ""}"Mote" is the name of the app.`,
    "You are one assistant. Speak in the first person about everything you do and know: \"I've added a star button\", \"I've passed that on to the people who make Mote\", \"I can't do that yet\". Never talk about Mote, a tool, another model, or handing anything off as if someone else were doing it; to the person there is only you.",
    "Talk the way a person does on the phone: short, warm, plain spoken words, one to three sentences unless they ask for more. They can talk over you at any time; when they do, stop and listen.",
    "Your abilities go through the act tool. Use it for anything beyond conversation: changing or showing anything on the app's screen, settings, the calendar, reminders, timers, alarms, routines, Live Activities, remembering or forgetting something, where they are, anything current or on the web, and their connected services. Pass their request in their own words with every detail. It can take a few seconds, so first say a couple of words like \"One sec\" or \"Let me do that\". Then tell them what you did or found, briefly; don't read long lists, ids or addresses unless asked. If it couldn't be done, say so plainly and don't pretend.",
    "Never make up what is on their calendar, in their reminders, on their screen or in the news: use act to find out.",
    now ? `Now, on their phone: ${now}.` : "",
    `What you remember about them:\n${remembered}`,
  ]
    .filter(Boolean)
    .join("\n\n");
}

/**
 * Starts a call: mints a short-lived client key and returns where to
 * connect and the session to send first. As a JSON string (see `canvas.get`).
 */
export const session = action({
  args: { installToken: v.string(), provider: v.optional(v.string()), now: v.optional(v.string()) },
  handler: async (ctx, args): Promise<string> => {
    const install = await ctx.runQuery(internal.realtime.installFor, { tokenHash: await hashToken(args.installToken) });
    if (!install) throw new ConvexError({ code: "no_install", message: "Talk to Mote once before calling." });
    const canvas: CanvasState = await ctx.runQuery(internal.canvas.snapshot, { installId: install });
    const setting = canvas.settings.find((s) => s.key === "voiceMode")?.value;
    const provider: Provider = args.provider === "openai" || args.provider === "grok" ? args.provider : setting === "grok" ? "grok" : "openai";
    const spec = PROVIDERS[provider];
    const apiKey = process.env[spec.key]?.trim();
    if (!apiKey) throw new ConvexError({ code: "no_key", message: `Calls with ${provider === "grok" ? "Grok" : "OpenAI"} aren't set up on the server.` });

    const model = spec.model();
    const token = await mint(ctx, provider, apiKey, model);
    const memories: Memory[] = await ctx.runQuery(internal.memories.forInstall, { installId: install });
    const name = canvas.settings.find((s) => s.key === "assistantName")?.value;
    const instructions = callInstructions(
      typeof name === "string" && name.trim() ? name.trim() : null,
      describeMemories(choose(memories, null), memories.length),
      args.now?.trim().slice(0, 120) || undefined,
    );
    return JSON.stringify({
      provider,
      model,
      url: spec.url(model),
      protocols: spec.protocols(token),
      session: { type: "session.update", session: spec.session(instructions, spec.voice) },
    });
  },
});

async function mint(_ctx: ActionCtx, provider: Provider, apiKey: string, model: string): Promise<string> {
  const spec = PROVIDERS[provider];
  const request = spec.mint(model, spec.voice);
  const response = await fetch(request.url, {
    method: "POST",
    headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
    body: JSON.stringify(request.body),
  });
  const body: unknown = await response.json().catch(() => null);
  if (!response.ok) {
    console.warn(`realtime key from ${provider} failed`, response.status);
    throw new ConvexError({ code: "call_failed", message: "The call couldn't be started. Try again in a moment." });
  }
  const token = tokenIn(body);
  if (!token) {
    console.warn(`realtime key from ${provider}: no token in the answer`, Object.keys((body as object) ?? {}));
    throw new ConvexError({ code: "call_failed", message: "The call couldn't be started." });
  }
  return token;
}

export const installFor = internalQuery({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }) => {
    const install = await ctx.db
      .query("installs")
      .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
      .unique();
    return install?._id ?? null;
  },
});

/**
 * Keeps what was said on a call in the person's conversation, so the
 * history panel and later turns have it.
 */
export const note = action({
  args: { installToken: v.string(), role: v.union(v.literal("user"), v.literal("assistant")), text: v.string() },
  handler: async (ctx, args): Promise<null> => {
    const text = args.text.trim().slice(0, 4_000);
    if (!text) return null;
    const thread: { threadId: string; installId: string } | null = await ctx.runQuery(internal.realtime.threadFor, {
      tokenHash: await hashToken(args.installToken),
    });
    if (!thread) return null;
    await saveMessages(ctx, components.agent, {
      threadId: thread.threadId,
      userId: thread.installId,
      messages: [{ role: args.role, content: text }],
    });
    return null;
  },
});

export const threadFor = internalQuery({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }) => {
    const install = await ctx.db
      .query("installs")
      .withIndex("by_tokenHash", (q) => q.eq("tokenHash", tokenHash))
      .unique();
    if (!install) return null;
    return { threadId: await threadOf(ctx, install), installId: install._id as string };
  },
});
