import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import { ALWAYS_SHOWN, choose, clean, describe as list, MAX_MEMORY_CHARS, type Memory } from "./memories";
import { hashToken } from "./identity";
import schema from "./schema";
import { findMemories } from "./turns";

const modules = import.meta.glob("./**/*.ts");

const many = (count: number): Memory[] =>
  Array.from({ length: count }, (_, i) => ({ id: `m${i}`, text: `Fact number ${i}`, at: i }));

describe("a memory before it is stored", () => {
  test("is tidied to one line", () => {
    expect(clean("  Their partner\n is   called Dana ")).toEqual({ ok: true, text: "Their partner is called Dana" });
  });

  test("can't be empty or an essay", () => {
    expect(clean("   ").ok).toBe(false);
    expect(clean("x".repeat(MAX_MEMORY_CHARS + 1)).ok).toBe(false);
  });
});

describe("which memories go in the prompt", () => {
  test("all of them, while they fit", () => {
    const few = many(ALWAYS_SHOWN);
    expect(choose(few, null)).toEqual(few);
    expect(list(few, few.length)).not.toContain("search_memories");
  });

  test("past that, the ones Jev says bear on the message, plus the newest", () => {
    const all = many(100);
    const shown = choose(all, { m3: 0.9, m5: 0.31, m7: 0.1 });
    const ids = shown.map((m) => m.id);
    expect(ids.slice(0, 2)).toEqual(["m3", "m5"]);
    expect(ids).not.toContain("m7");
    expect(ids).toContain("m99");
    expect(shown.length).toBeLessThanOrEqual(ALWAYS_SHOWN);
    expect(list(shown, all.length)).toContain(`${shown.length} of 100`);
  });

  test("with no word from Jev, the newest", () => {
    const shown = choose(many(100), null);
    expect(shown).toHaveLength(ALWAYS_SHOWN);
    expect(shown[0].id).toBe("m99");
  });

  test("nothing remembered reads as nothing", () => {
    expect(list([], 0)).toBe("nothing yet");
  });
});

describe("searching memories", () => {
  const all: Memory[] = [
    { id: "a", text: "Their dentist is Dr. Okafor on Pine Street", at: 1 },
    { id: "b", text: "They are vegetarian", at: 2 },
  ];

  test("goes by Jev when it answered", () => {
    expect(findMemories(all, "what can they eat", { a: 0.05, b: 0.9 }).memories).toEqual([{ id: "b", fact: "They are vegetarian" }]);
  });

  test("falls back to shared words when it didn't", () => {
    expect(findMemories(all, "who is my dentist", null).memories.map((m) => m.id)).toEqual(["a"]);
  });
});

describe("the memory store", () => {
  const twoInstalls = async () => {
    const t = convexTest(schema, modules);
    const [mine, theirs] = await t.run(async (ctx) => [
      await ctx.db.insert("installs", { tokenHash: "one", threadId: "t1" }),
      await ctx.db.insert("installs", { tokenHash: "two", threadId: "t2" }),
    ]);
    return { t, mine, theirs };
  };

  test("remembers a fact once, however it is capitalised", async () => {
    const { t, mine } = await twoInstalls();
    const first = await t.mutation(internal.memories.add, { installId: mine, text: "They are vegetarian" });
    const again = await t.mutation(internal.memories.add, { installId: mine, text: "they are VEGETARIAN" });
    expect(first.ok && again.ok && again.id === first.id && again.alreadyKnown).toBe(true);
    expect(await t.query(internal.memories.forInstall, { installId: mine })).toHaveLength(1);
  });

  test("forgets by id, with or without the brackets, and only its own", async () => {
    const { t, mine, theirs } = await twoInstalls();
    const kept = await t.mutation(internal.memories.add, { installId: theirs, text: "They live in Leeds" });
    const gone = await t.mutation(internal.memories.add, { installId: mine, text: "They drive a Rivian" });
    if (!kept.ok || !gone.ok) throw new Error("not stored");

    expect((await t.mutation(internal.memories.remove, { installId: mine, id: kept.id })).ok).toBe(false);
    expect(await t.mutation(internal.memories.remove, { installId: mine, id: `[${gone.id}]` })).toEqual({ ok: true, forgot: "They drive a Rivian" });
    expect((await t.mutation(internal.memories.remove, { installId: mine, id: "nonsense" })).ok).toBe(false);
    expect(await t.query(internal.memories.forInstall, { installId: theirs })).toHaveLength(1);
  });

  test("the app can list them and forget one by touch, and only its own", async () => {
    const t = convexTest(schema, modules);
    const token = "a".repeat(64);
    const [mine, theirs] = await t.run(async (ctx) => [
      await ctx.db.insert("installs", { tokenHash: await hashToken(token), threadId: "t1" }),
      await ctx.db.insert("installs", { tokenHash: "two", threadId: "t2" }),
    ]);
    const older = await t.mutation(internal.memories.add, { installId: mine, text: "They live in Leeds" });
    await t.mutation(internal.memories.add, { installId: mine, text: "They drive a Rivian" });
    const other = await t.mutation(internal.memories.add, { installId: theirs, text: "They keep bees" });
    if (!older.ok || !other.ok) throw new Error("not stored");

    const listed = async () => (JSON.parse(await t.query(api.memories.list, { installToken: token })) as Memory[]).map((m) => m.text);
    expect(await listed()).toEqual(["They drive a Rivian", "They live in Leeds"]);
    await t.mutation(api.memories.forgetFromApp, { installToken: token, id: older.id });
    await t.mutation(api.memories.forgetFromApp, { installToken: token, id: other.id });
    expect(await listed()).toEqual(["They drive a Rivian"]);
    expect(await t.query(internal.memories.forInstall, { installId: theirs })).toHaveLength(1);
    // An app the server has never seen has nothing remembered.
    expect(await t.query(api.memories.list, { installToken: "z".repeat(64) })).toBe("[]");
  });

  test("forgetting everything leaves other people's alone", async () => {
    const { t, mine, theirs } = await twoInstalls();
    await t.mutation(internal.memories.add, { installId: mine, text: "One" });
    await t.mutation(internal.memories.add, { installId: mine, text: "Two" });
    await t.mutation(internal.memories.add, { installId: theirs, text: "Three" });
    expect(await t.mutation(internal.memories.clear, { installId: mine })).toEqual({ ok: true, forgot: 2 });
    expect(await t.query(internal.memories.forInstall, { installId: theirs })).toHaveLength(1);
  });
});
