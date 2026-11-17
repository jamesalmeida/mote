/// <reference types="vite/client" />
import rateLimiter from "@convex-dev/rate-limiter/test";
import { convexTest } from "convex-test";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { internal } from "./_generated/api";
import { canFile, issueBody, slugOf, tidy } from "./requests";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");

describe("a request before it is filed", () => {
  test("the same ability in different words is one request", () => {
    expect(slugOf("Export the chat history")).toBe(slugOf("Chat history export"));
    expect(slugOf("A way to see my saved memories")).toBe("memories-saved");
    expect(slugOf("Charts on the canvas")).not.toBe(slugOf("Photos on the canvas"));
    expect(slugOf("!!! ???")).toBe("");
  });

  test("is cut to length, on one line when it is a title, and mentions nobody", () => {
    expect(tidy("  Export \n chat\thistory ", 100, true)).toBe("Export chat history");
    expect(tidy("first line\n\n\n\nsecond   line", 100)).toBe("first line\n\nsecond line");
    expect(tidy("x".repeat(50), 10)).toHaveLength(10);
    expect(tidy("thanks @octocat and me@example.com", 100)).not.toMatch(/@[a-z]/);
  });

  test("reads as Mote's words, with what was missing when known", () => {
    expect(issueBody("They wanted a chart.", "No chart component.")).toContain("**What Mote couldn't do**\n\nNo chart component.");
    expect(issueBody("They wanted a chart.", "")).not.toContain("couldn't do");
  });
});

describe("filing a request", () => {
  type Call = { url: string; body: { title?: string; body: string; labels?: string[] }; authorization: string | null };
  let calls: Call[];
  let answers: Array<{ status: number; number?: number }>;

  beforeEach(() => {
    calls = [];
    answers = [];
    vi.stubEnv("REQUESTS_REPO", "someone/somewhere");
    vi.stubEnv("REQUESTS_GITHUB_TOKEN", "secret-token");
    vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
      calls.push({
        url,
        body: JSON.parse(String(init.body)),
        authorization: new Headers(init.headers).get("Authorization"),
      });
      const answer = answers.shift() ?? { status: 201, number: 7 };
      return new Response(JSON.stringify({ number: answer.number }), { status: answer.status });
    });
  });
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.unstubAllGlobals();
  });

  const setup = async () => {
    const t = convexTest(schema, modules);
    rateLimiter.register(t);
    const installId = await t.run((ctx) => ctx.db.insert("installs", { tokenHash: "one", threadId: "t1" }));
    const file = (title: string, wanted = "They wanted to save the conversation as a file.") =>
      t.action(internal.requests.file, { installId, title, wanted, missing: "A button action that exports." });
    return { t, file };
  };

  test("opens an issue, labelled, with the token and without the person", async () => {
    const { t, file } = await setup();
    expect(await file("Export chat history")).toMatchObject({ ok: true, passedOn: true, filedAs: expect.stringContaining("GitHub"), askedBefore: false });
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toBe("https://api.github.com/repos/someone/somewhere/issues");
    expect(calls[0].authorization).toBe("Bearer secret-token");
    expect(calls[0].body).toMatchObject({ title: "Export chat history", labels: ["from-mote"] });
    expect(calls[0].body.body).toContain("They wanted to save the conversation as a file.");
    expect(await t.run((ctx) => ctx.db.query("requests").collect())).toMatchObject([{ slug: "chat-export-history", issue: 7, asks: 1 }]);
  });

  test("the same request again adds to the issue instead of opening another", async () => {
    const { t, file } = await setup();
    await file("Export chat history");
    expect(await file("Chat history export", "They asked to email the chat to themselves.")).toMatchObject({ ok: true, passedOn: true, filedAs: expect.stringContaining("GitHub"), askedBefore: true });
    expect(calls[1].url).toBe("https://api.github.com/repos/someone/somewhere/issues/7/comments");
    expect(calls[1].body.body).toContain("email the chat");
    expect(await t.run((ctx) => ctx.db.query("requests").collect())).toMatchObject([{ issue: 7, asks: 2 }]);
  });

  test("an issue that has gone is replaced by a new one", async () => {
    const { t, file } = await setup();
    await file("Export chat history");
    answers.push({ status: 404 }, { status: 201, number: 12 });
    expect(await file("Export chat history")).toMatchObject({ ok: true, askedBefore: false });
    expect(await t.run((ctx) => ctx.db.query("requests").collect())).toMatchObject([{ issue: 12, asks: 2 }]);
  });

  test("a refusal from GitHub is reported, not thrown, and nothing is recorded", async () => {
    const { t, file } = await setup();
    answers.push({ status: 401 });
    expect(await file("Export chat history")).toMatchObject({ ok: false });
    expect(await t.run((ctx) => ctx.db.query("requests").collect())).toEqual([]);
  });

  test("one device can only pass on so many in a day", async () => {
    const { file } = await setup();
    const outcomes = [];
    for (let i = 0; i < 102; i++) outcomes.push((await file(`Ability number ${i}`)).ok);
    expect(outcomes).toEqual([...Array(100).fill(true), false, false]);
    expect(calls).toHaveLength(100);
  });

  test("with nowhere to send them, nothing is sent and the tool isn't offered", async () => {
    const { file } = await setup();
    vi.stubEnv("REQUESTS_GITHUB_TOKEN", "");
    expect(canFile()).toBe(false);
    expect(await file("Export chat history")).toMatchObject({ ok: false });
    expect(calls).toEqual([]);
  });

  test("a title with nothing in it is sent back to be fixed", async () => {
    const { file } = await setup();
    expect(await file("the a of")).toMatchObject({ ok: false });
    expect(calls).toEqual([]);
  });
});
