/// <reference types="vite/client" />
import agent from "@convex-dev/agent/test";
import { convexTest } from "convex-test";
import { expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import { hashToken } from "./identity";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const TOKEN = "t".repeat(64);
const OTHER = "o".repeat(64);

async function setup() {
  const t = convexTest(schema, modules);
  agent.register(t);
  const { installId } = await t.mutation(internal.installs.ensure, { tokenHash: await hashToken(TOKEN) });
  await t.mutation(internal.installs.ensure, { tokenHash: await hashToken(OTHER) });
  const pending = async (token = TOKEN) => JSON.parse(await t.query(api.device.pending, { installToken: token }));
  return { t, installId, pending };
}

test("a request reaches the phone, and its answer reaches the turn", async () => {
  const { t, installId, pending } = await setup();
  const id = await t.mutation(internal.device.enqueue, { installId, tool: "calendar.events", args: '{"from":"a","to":"b"}' });

  expect(await pending()).toMatchObject([{ id, tool: "calendar.events", args: '{"from":"a","to":"b"}' }]);
  expect(await t.query(internal.device.outcome, { id })).toEqual({ status: "pending", result: null });

  await t.mutation(api.device.complete, { installToken: TOKEN, id, ok: true, result: '[{"title":"Dentist"}]' });
  expect(await t.query(internal.device.outcome, { id })).toEqual({ status: "done", result: '[{"title":"Dentist"}]' });
  expect(await pending()).toEqual([]);
});

test("a phone only sees, and can only answer, its own requests", async () => {
  const { t, installId, pending } = await setup();
  const id = await t.mutation(internal.device.enqueue, { installId, tool: "reminders.list", args: "{}" });

  expect(await pending(OTHER)).toEqual([]);
  await expect(t.mutation(api.device.complete, { installToken: OTHER, id, ok: true, result: "[]" })).rejects.toThrow();
  expect(await t.query(internal.device.outcome, { id })).toMatchObject({ status: "pending" });
});

test("a failure is reported as a failure", async () => {
  const { t, installId } = await setup();
  const id = await t.mutation(internal.device.enqueue, { installId, tool: "calendar.events", args: "{}" });
  await t.mutation(api.device.complete, { installToken: TOKEN, id, ok: false, result: "Calendar access was refused." });
  expect(await t.query(internal.device.outcome, { id })).toEqual({ status: "failed", result: "Calendar access was refused." });
});

test("an abandoned request leaves the queue, and a late answer doesn't revive it", async () => {
  const { t, installId, pending } = await setup();
  const id = await t.mutation(internal.device.enqueue, { installId, tool: "calendar.create", args: "{}" });
  await t.mutation(internal.device.abandon, { id });

  expect(await pending()).toEqual([]);
  await t.mutation(api.device.complete, { installToken: TOKEN, id, ok: true, result: '{"id":"e1"}' });
  expect(await t.query(internal.device.outcome, { id })).toMatchObject({ status: "failed" });
});

test("an oversized answer is refused instead of stored", async () => {
  const { t, installId } = await setup();
  const id = await t.mutation(internal.device.enqueue, { installId, tool: "calendar.events", args: "{}" });
  await t.mutation(api.device.complete, { installToken: TOKEN, id, ok: true, result: "x".repeat(100_001) });
  expect(await t.query(internal.device.outcome, { id })).toMatchObject({ status: "failed" });
});
