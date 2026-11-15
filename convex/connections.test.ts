/// <reference types="vite/client" />
import agent from "@convex-dev/agent/test";
import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import { cacheableTools, checkUrl, resultText, slugFor, toolNameFor } from "./connectionRules";
import { hashToken } from "./identity";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const TOKEN = "t".repeat(64);
const OTHER = "o".repeat(64);

describe("connection rules", () => {
  test("only public https addresses are accepted", () => {
    expect(checkUrl(" https://mcp.example.com/mcp#frag ")).toEqual({ ok: true, value: "https://mcp.example.com/mcp" });
    for (const bad of [
      "http://mcp.example.com/mcp",
      "https://localhost/mcp",
      "https://printer.local/mcp",
      "https://10.0.0.5/mcp",
      "https://192.168.1.10/mcp",
      "https://172.20.0.1/mcp",
      "https://169.254.169.254/latest/meta-data",
      "https://[::1]/mcp",
      "https://intranet/mcp",
      "https://user:secret@mcp.example.com/mcp",
      "ftp://mcp.example.com",
      "not a url",
    ]) {
      expect(checkUrl(bad).ok, bad).toBe(false);
    }
  });

  test("names become safe slugs and tool names", () => {
    expect(slugFor("My Memex!")).toEqual({ ok: true, value: "my_memex" });
    expect(slugFor("42 things")).toEqual({ ok: true, value: "c_42_things" });
    expect(slugFor("!!!").ok).toBe(false);
    expect(toolNameFor("memex", "items.search")).toBe("memex__items_search");
    expect(toolNameFor("memex", "x".repeat(100)).length).toBe(64);
    expect(toolNameFor("memex", "!!!")).toBe("memex__tool");
  });

  test("oversized, nameless and duplicate tools are skipped, and the list is capped", () => {
    const { tools, skipped } = cacheableTools([
      { name: "search", description: "Find things", inputSchema: { type: "object", properties: { q: { type: "string" } } } },
      { name: "", description: "nameless" },
      { name: "huge", inputSchema: { type: "object", description: "x".repeat(9_000) } },
      { name: "search!", description: "collides with search once sanitized" },
      { name: "bare" },
    ]);
    expect(tools.map((t) => t.name)).toEqual(["search", "bare"]);
    expect(skipped).toBe(3);
    expect(JSON.parse(tools[1].inputSchema)).toEqual({ type: "object", properties: {} });

    const many = cacheableTools(Array.from({ length: 40 }, (_, i) => ({ name: `tool${i}` })));
    expect(many.tools.length).toBe(30);
    expect(many.skipped).toBe(10);
  });

  test("a tool result becomes clipped text, and errors are marked", () => {
    expect(resultText({ content: [{ type: "text", text: "one" }, { type: "image", data: "…" }, { type: "text", text: "two" }] })).toEqual({
      ok: true,
      text: "one\n[image content omitted]\ntwo",
    });
    expect(resultText({ content: [{ type: "text", text: "nope" }], isError: true })).toEqual({ ok: false, text: "nope" });
    expect(resultText({ content: [], structuredContent: { n: 1 } })).toEqual({ ok: true, text: '{"n":1}' });
    expect(resultText({ content: [] }).text).toBe("(the service returned nothing)");
    expect(resultText({ toolResult: { legacy: true } })).toEqual({ ok: true, text: '{"legacy":true}' });
    const long = resultText({ content: [{ type: "text", text: "x".repeat(30_000) }] });
    expect(long.text.length).toBeLessThan(20_100);
    expect(long.text.endsWith("[truncated]")).toBe(true);
  });
});

describe("stored connections", () => {
  async function setup() {
    const t = convexTest(schema, modules);
    agent.register(t);
    const { installId } = await t.mutation(internal.installs.ensure, { tokenHash: await hashToken(TOKEN) });
    const add = (name: string, authorization?: string) =>
      t.mutation(internal.connections.store, {
        installId,
        name,
        label: name.toUpperCase(),
        url: `https://${name}.example.com/mcp`,
        authorization,
        tools: [{ name: "search", description: "Find things", inputSchema: "{}" }],
      });
    const list = async (token = TOKEN) => JSON.parse(await t.query(api.connections.list, { installToken: token }));
    return { t, installId, add, list };
  }

  test("the app never receives the token; the turn does", async () => {
    const { t, installId, add, list } = await setup();
    await add("memex", "Bearer s3cret");

    const shown = await list();
    expect(shown).toEqual([{ name: "memex", label: "MEMEX", host: "memex.example.com", hasToken: true, tools: ["search"] }]);
    expect(JSON.stringify(shown)).not.toContain("s3cret");

    const forTurn = await t.query(internal.connections.forTurn, { installId });
    expect(forTurn[0].authorization).toBe("Bearer s3cret");
  });

  test("another install sees and can remove nothing", async () => {
    const { t, add, list } = await setup();
    await add("memex");
    expect(await list(OTHER)).toEqual([]);
    await t.mutation(api.connections.remove, { installToken: OTHER, name: "memex" });
    expect((await list()).length).toBe(1);
  });

  test("re-adding a name replaces it; removing deletes it; five is the limit", async () => {
    const { t, add, list } = await setup();
    await add("memex", "Bearer old");
    await add("memex", "Bearer new");
    expect((await list()).length).toBe(1);

    for (const name of ["a", "b", "c", "d"]) expect(await add(name)).toEqual({ ok: true });
    expect(await add("e")).toMatchObject({ ok: false });
    expect((await list()).length).toBe(5);

    await t.mutation(api.connections.remove, { installToken: TOKEN, name: "memex" });
    expect((await list()).map((c: { name: string }) => c.name)).toEqual(["a", "b", "c", "d"]);
  });
});
