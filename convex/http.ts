import { httpRouter } from "convex/server";
import { ConvexError } from "convex/values";
import { httpAction } from "./_generated/server";
import { agentFor, fallbackFor, prepareTurn } from "./turns";

/**
 * `POST /turn` — one conversational turn, streamed.
 *
 * The app speaks Mote's answer sentence by sentence as it arrives, so the
 * first words start before the model has finished. The body is
 * `{ installToken, text, model?, now? }`; the response is newline-delimited JSON:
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
    const { installToken, text, model, now } = body as Record<string, unknown>;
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
      turn = await prepareTurn(ctx, { installToken, text, model, now });
    } catch (error) {
      const { code, message } = describe(error);
      return refuse(code === "rate_limited" ? 429 : 400, code, message);
    }

    const stream = new ReadableStream<Uint8Array>({
      async start(controller) {
        let saidAnything = false;

        const answerWith = async (model: typeof turn.model) => {
          const { mote, thread, request: generation } = agentFor(turn, model);
          const result = await mote.streamText(ctx, thread, generation);
          // The model can speak, call tools, then speak again. Those are
          // separate steps whose text would otherwise arrive glued together
          // ("…the facts.Switched to…"), so a line break marks each new step.
          let stepBreakDue = false;
          for await (const part of result.fullStream) {
            if (part.type === "start-step") {
              stepBreakDue = saidAnything;
            } else if (part.type === "text-delta" && part.text) {
              controller.enqueue(line({ type: "text", text: stepBreakDue ? `\n${part.text}` : part.text }));
              stepBreakDue = false;
              saidAnything = true;
            } else if (part.type === "error") {
              throw part.error;
            }
          }
          // Settles only once every step, tool call and save has finished.
          await result.text;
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

export default http;
