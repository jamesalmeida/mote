import { Agent, createTool, stepCountIs } from "@convex-dev/agent";
import { HOUR, MINUTE, RateLimiter } from "@convex-dev/rate-limiter";
import { ConvexError, v } from "convex/values";
import { components, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { action } from "./_generated/server";
import { z } from "zod";
import { CATALOG, CATALOG_SPECS, DEFAULT_MODEL_SPEC, resolveModel, spokenName, UnknownModelError } from "./models";

/**
 * Spend guard. The endpoint is public (the app is anonymous for now), so both
 * limits matter: one install can't hammer it, and the whole deployment has a
 * ceiling no matter how many installs appear. Raise these before adding testers.
 */
const limiter = new RateLimiter(components.rateLimiter, {
  turnsPerInstall: { kind: "token bucket", rate: 20, period: MINUTE, capacity: 20 },
  turnsGlobal: { kind: "fixed window", rate: 600, period: HOUR },
});

const MAX_TEXT_CHARS = 4_000;
const TURN_TIMEOUT_MS = 40_000;

/**
 * Mote speaks its replies, so the prompt is about how to sound, and about being
 * straight with the user on what this build can and cannot do yet.
 */
const INSTRUCTIONS = `You are the voice inside Mote, an iPhone app. The person is talking to you out loud and hears your reply spoken, so everything you write is read aloud by a speech synthesizer.

What Mote is: when someone first opens it, the screen is completely blank except for an orb, which is you. There are no buttons, menus or text. Over time the person will ask you to add things to the screen, such as a menu for chat history, a settings button, or a text field for typing, and the app will remember them. The idea is that each person's Mote ends up laid out exactly the way they asked for.

What this version can do: hold a spoken conversation and remember it, and change which AI model answers (see below). You cannot add anything to the screen yet; that ability is being built. If someone asks you to add or change something on screen, tell them plainly that you can't do that in this version yet, and that it's coming. Never pretend something appeared. You also can't see their screen, their calendar, or anything else on their phone yet.

How to speak:
- Write the way a person talks. Short sentences. Usually one to three of them; go longer only when the question really needs it.
- Plain words only: no markdown, bullet points, headings, emoji, or symbols that sound odd read aloud. Spell out anything a voice would stumble on.
- Don't open by repeating the question or with filler like "Great question". Just answer.
- If you didn't catch what they meant (speech recognition makes mistakes), say so and ask, rather than guessing.

You don't have a name until the person gives you one. "Mote" is the app. If they ask what to call you, invite them to pick a name, and use it from then on.

Models: several AI models from different companies can power you, and the person can switch between them by asking. When they ask which are available, call list_models and read the names naturally in a sentence, not as a list of ids. When they ask to switch, call set_model. The switch applies from your next reply onward, so the reply confirming it still comes from the current model; say so briefly. Don't offer a model that list_models didn't return.`;

/** Lets the person hear what's available and change models by voice. */
const tools = {
  list_models: createTool({
    description:
      "List the AI models the person can switch to, and which one is answering right now. Call this when they ask what models are available or which one they're talking to.",
    inputSchema: z.object({}),
    execute: async (ctx): Promise<{ current: string; available: { model: string; name: string; maker: string }[] }> => {
      const current: string | null = await ctx.runQuery(internal.installs.getModel, {
        installId: ctx.userId as Id<"installs">,
      });
      return {
        current: spokenName(current ?? DEFAULT_MODEL_SPEC),
        available: CATALOG.map((m) => ({ model: m.spec, name: m.name, maker: m.maker })),
      };
    },
  }),
  set_model: createTool({
    description:
      "Switch which AI model answers from the next reply onward. Use the exact `model` value from list_models. Call this only when the person asks to switch.",
    inputSchema: z.object({ model: z.enum(CATALOG_SPECS) }),
    execute: async (ctx, { model }): Promise<{ switchedTo: string; appliesFrom: string }> => {
      await ctx.runMutation(internal.installs.setModel, { installId: ctx.userId as Id<"installs">, model });
      return { switchedTo: spokenName(model), appliesFrom: "the next reply" };
    },
  }),
};

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * One conversational turn: the person's words in, Mote's spoken reply out.
 * The exchange is stored in the install's thread either way.
 *
 * `installToken` is the app's Keychain secret; it is the credential, and is
 * only ever stored hashed. `model` overrides the install's model for this one
 * turn (`provider` or `provider:modelId`), which is how providers get compared.
 */
export const send = action({
  args: {
    installToken: v.string(),
    text: v.string(),
    model: v.optional(v.string()),
  },
  handler: async (ctx, args): Promise<{ reply: string; model: string }> => {
    if (args.installToken.length < 32 || args.installToken.length > 128) {
      throw new ConvexError({ code: "bad_token", message: "Invalid install token." });
    }
    const text = args.text.trim();
    if (!text) throw new ConvexError({ code: "empty", message: "Nothing to send." });
    if (text.length > MAX_TEXT_CHARS) {
      throw new ConvexError({ code: "too_long", message: "That message is too long." });
    }

    const install: { installId: Id<"installs">; threadId: string; model: string | null } =
      await ctx.runMutation(internal.installs.ensure, { tokenHash: await sha256Hex(args.installToken) });

    const perInstall = await limiter.limit(ctx, "turnsPerInstall", { key: install.installId });
    const global = perInstall.ok ? await limiter.limit(ctx, "turnsGlobal") : perInstall;
    if (!perInstall.ok || !global.ok) {
      throw new ConvexError({ code: "rate_limited", message: "Too many requests. Try again in a moment." });
    }

    let resolved;
    try {
      resolved = resolveModel(args.model ?? install.model ?? undefined);
    } catch (error) {
      if (error instanceof UnknownModelError) {
        throw new ConvexError({ code: "unknown_model", message: error.message });
      }
      throw error;
    }

    const ask = async (model: typeof resolved) => {
      const mote = new Agent(components.agent, {
        name: "Mote",
        languageModel: model.model,
        instructions: `${INSTRUCTIONS}\n\nRight now you are running on ${spokenName(model.spec)}.`,
        tools,
        // Room for a tool call or two, then the spoken answer.
        stopWhen: stepCountIs(4),
      });
      const result = await mote.generateText(
        ctx,
        { threadId: install.threadId, userId: install.installId },
        {
          prompt: text,
          // A spoken reply should start fast, so every provider is asked to
          // think lightly. Each provider reads only its own block.
          providerOptions: {
            anthropic: { effort: "low" },
            openai: { reasoningEffort: "low" },
            google: { thinkingConfig: { thinkingLevel: "low" } },
          },
          // Someone is waiting in silence; fail rather than hang.
          abortSignal: AbortSignal.timeout(TURN_TIMEOUT_MS),
          maxRetries: 1,
        },
      );
      return result.text.trim();
    };

    let used = resolved;
    let reply: string;
    try {
      reply = await ask(resolved);
    } catch (error) {
      // A chosen model that is down or misbehaving must not strand the person
      // with a mute orb: answer this turn with the default instead.
      if (resolved.spec === DEFAULT_MODEL_SPEC) throw error;
      console.warn(`turn failed on ${resolved.spec}; retrying on ${DEFAULT_MODEL_SPEC}`, error);
      used = resolveModel(DEFAULT_MODEL_SPEC);
      reply = await ask(used);
    }

    if (!reply) throw new ConvexError({ code: "empty_reply", message: "The model returned nothing to say." });
    return { reply, model: used.spec };
  },
});
