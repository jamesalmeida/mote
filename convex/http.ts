import { httpRouter } from "convex/server";
import { ConvexError } from "convex/values";
import { internal } from "./_generated/api";
import { httpAction } from "./_generated/server";
import { receive } from "./attachments";
import { SAMPLE_RATE, synthesize } from "./speech";
import { agentFor, fallbackFor, prepareTurn, recordTurn, usageOf, type TurnUsage } from "./turns";

/**
 * `POST /turn` — one conversational turn, streamed.
 *
 * The app speaks Mote's answer sentence by sentence as it arrives, so the
 * first words start before the model has finished. The body is
 * `{ installToken, text, model?, now?, attachments?, surface?, sharing?, can?, routing? }` (`attachments`
 * are ids from `POST /upload`; `surface` is `"share"` when the message comes
 * from the share sheet and `"screen"` when the last attachment is the
 * person's screen while they talk to Mote from another app; `can` lists the
 * parts, sources and commands the app can draw; `routing` overrides the
 * `toolRouting` setting for one turn); the response is
 * newline-delimited JSON:
 *
 *   {"type":"text","text":"…"}            any number of these, in order
 *   {"type":"done","model":"provider:id"} last line of a turn that worked
 *   {"type":"error","code":"…","message":"…"}   last line of one that didn't
 *
 * A request refused before the model runs (bad token, rate limit) gets a
 * non-200 status with a single `error` line instead.
 */
const http = httpRouter();

const line = (value: unknown) => new TextEncoder().encode(`${JSON.stringify(value)}\n`);

function describe(error: unknown): { code: string; message: string } {
  if (error instanceof ConvexError && typeof error.data === "object" && error.data !== null) {
    const data = error.data as { code?: unknown; message?: unknown };
    if (typeof data.code === "string" && typeof data.message === "string") {
      return { code: data.code, message: data.message };
    }
  }
  return { code: "failed", message: "The model couldn't answer." };
}

http.route({
  path: "/turn",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const headers = { "Content-Type": "application/x-ndjson; charset=utf-8", "Cache-Control": "no-store" };
    const refuse = (status: number, code: string, message: string) =>
      new Response(line({ type: "error", code, message }), { status, headers });

    const body: unknown = await request.json().catch(() => null);
    if (typeof body !== "object" || body === null) return refuse(400, "bad_request", "Expected a JSON body.");
    const { installToken, text, model, now, attachments, surface, sharing, can, routing } = body as Record<string, unknown>;
    if (typeof installToken !== "string" || typeof text !== "string") {
      return refuse(400, "bad_request", "installToken and text are required strings.");
    }
    if (model !== undefined && typeof model !== "string") {
      return refuse(400, "bad_request", "model must be a string.");
    }
    if (now !== undefined && typeof now !== "string") {
      return refuse(400, "bad_request", "now must be a string.");
    }

    let turn;
    try {
      turn = await prepareTurn(ctx, {
        installToken,
        text,
        model,
        now,
        attachments,
        surface: surface === "share" || surface === "screen" ? surface : "app",
        sharing: typeof sharing === "boolean" ? sharing : undefined,
        can,
        routing: routing === "all" || routing === "jev" ? routing : undefined,
      });
    } catch (error) {
      const { code, message } = describe(error);
      return refuse(code === "rate_limited" ? 429 : 400, code, message);
    }

    const stream = new ReadableStream<Uint8Array>({
      async start(controller) {
        let saidAnything = false;
        let firstTextMs: number | undefined;
        let usage: TurnUsage = {};
        const toolsCalled: string[] = [];

        const answerWith = async (model: typeof turn.model) => {
          const { mote, thread, request: generation } = agentFor(turn, model);
          const result = await mote.streamText(ctx, thread, generation);
          // The model can speak, call tools, then speak again. Those are
          // separate stretches of text that would otherwise arrive glued
          // together ("…the facts.Switched to…"), so a line break ends each
          // one. It is sent the moment a tool call begins, not when the next
          // words arrive: the app speaks up to a line break at once, so "Let
          // me check." is heard while a slow tool is still running.
          let saidSinceBreak = false;
          const endStretch = () => {
            if (!saidSinceBreak) return;
            controller.enqueue(line({ type: "text", text: "\n" }));
            saidSinceBreak = false;
          };
          for await (const part of result.fullStream) {
            if (part.type === "start-step" || part.type === "tool-input-start" || part.type === "tool-call") {
              if (part.type === "tool-call") toolsCalled.push(part.toolName);
              endStretch();
            } else if (part.type === "text-delta" && part.text) {
              controller.enqueue(line({ type: "text", text: part.text }));
              saidSinceBreak = true;
              saidAnything = true;
              firstTextMs ??= Date.now() - turn.started;
            } else if (part.type === "error") {
              throw part.error;
            }
          }
          // Settles only once every step, tool call and save has finished.
          await result.text;
          usage = usageOf(await result.totalUsage);
        };

        try {
          let used = turn.model;
          try {
            await answerWith(used);
          } catch (error) {
            // Fall back to the default model, but only if the person has heard
            // nothing yet; restarting mid-sentence would say things twice.
            const fallback = fallbackFor(used);
            if (!fallback || saidAnything) throw error;
            console.warn(`turn failed on ${used.spec}; retrying on ${fallback.spec}`, error);
            used = fallback;
            await answerWith(used);
          }
          if (!saidAnything) throw new ConvexError({ code: "empty_reply", message: "The model returned nothing to say." });
          controller.enqueue(line({ type: "done", model: used.spec }));
          // After the reply is out: how the turn was routed, beside what it used and cost.
          await recordTurn(ctx, turn, toolsCalled, usage, firstTextMs);
        } catch (error) {
          console.error("turn failed", error);
          controller.enqueue(line({ type: "error", ...describe(error) }));
        } finally {
          controller.close();
        }
      },
    });

    return new Response(stream, { status: 200, headers });
  }),
});

/**
 * `POST /speak` — one sentence of Mote's reply as audio, streamed.
 *
 * The body is `{ installToken, text }`. A 200 response is raw 16-bit
 * little-endian mono PCM at the rate in `Content-Type`, in the voice the
 * install has chosen. Anything else is a JSON `{ code, message }`; the app
 * then says that sentence with the phone's own voice instead.
 */
http.route({
  path: "/speak",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const refuse = (status: number, code: string, message: string) =>
      new Response(JSON.stringify({ code, message }), {
        status,
        headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
      });

    const body: unknown = await request.json().catch(() => null);
    if (typeof body !== "object" || body === null) return refuse(400, "bad_request", "Expected a JSON body.");
    const { installToken, text } = body as Record<string, unknown>;
    if (typeof installToken !== "string" || typeof text !== "string") {
      return refuse(400, "bad_request", "installToken and text are required strings.");
    }

    try {
      const audio = await synthesize(ctx, { installToken, text });
      return new Response(audio, {
        status: 200,
        headers: { "Content-Type": `audio/pcm;rate=${SAMPLE_RATE}`, "Cache-Control": "no-store" },
      });
    } catch (error) {
      const { code, message } = describe(error);
      const status = code === "rate_limited" ? 429 : code === "unavailable" || code === "failed" ? 502 : 400;
      return refuse(status, code, message);
    }
  }),
});

/**
 * `POST /upload` — one image to go with the next turn.
 *
 * The body is the image itself (JPEG, PNG or WebP, already shrunk by the
 * app); the install token travels in `Authorization: Bearer …`. Answers
 * `{ id }`, which the turn then lists in `attachments`.
 */
http.route({
  path: "/upload",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const answer = (status: number, value: unknown) =>
      new Response(JSON.stringify(value), {
        status,
        headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
      });
    const installToken = (request.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    if (!installToken) return answer(401, { code: "bad_request", message: "An install token is required." });
    try {
      const id = await receive(ctx, { installToken, mediaType: request.headers.get("Content-Type"), body: await request.blob() });
      return answer(200, { id });
    } catch (error) {
      const { code, message } = describe(error);
      return answer(code === "rate_limited" ? 429 : code === "failed" ? 500 : 400, { code, message });
    }
  }),
});

export default http;
