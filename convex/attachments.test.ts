/// <reference types="vite/client" />
import agent from "@convex-dev/agent/test";
import rateLimiter from "@convex-dev/rate-limiter/test";
import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { internal } from "./_generated/api";
import { attachmentIds, checkUpload, MAX_IMAGE_BYTES, MAX_IMAGES_PER_TURN } from "./attachments";
import { imagesIn } from "./history";
import { hashToken } from "./identity";
import { buildComponent } from "./layout";
import schema from "./schema";
import { loadSettings } from "./settings";

const modules = import.meta.glob("./**/*.ts");

describe("uploads", () => {
  test("only real images of a sensible size are accepted", () => {
    expect(checkUpload("image/jpeg", 1_000)).toEqual({ ok: true, mediaType: "image/jpeg" });
    expect(checkUpload("IMAGE/PNG; charset=binary", 1_000)).toEqual({ ok: true, mediaType: "image/png" });
    expect(checkUpload("application/pdf", 1_000)).toMatchObject({ ok: false, code: "bad_type" });
    expect(checkUpload(null, 1_000)).toMatchObject({ ok: false, code: "bad_type" });
    expect(checkUpload("image/jpeg", 0)).toMatchObject({ ok: false, code: "empty" });
    expect(checkUpload("image/jpeg", MAX_IMAGE_BYTES + 1)).toMatchObject({ ok: false, code: "too_large" });
  });

  test("a turn names at most four images, each once", () => {
    expect(attachmentIds(undefined)).toEqual({ ok: true, ids: [] });
    expect(attachmentIds(["a", "b", "a"])).toEqual({ ok: true, ids: ["a", "b"] });
    expect(attachmentIds("a")).toMatchObject({ ok: false });
    expect(attachmentIds([1])).toMatchObject({ ok: false });
    expect(attachmentIds(Array.from({ length: MAX_IMAGES_PER_TURN + 1 }, (_, i) => `id${i}`))).toMatchObject({ ok: false });
  });

  test("an image can only be attached by the install that uploaded it", async () => {
    const t = convexTest(schema, modules);
    agent.register(t);
    rateLimiter.register(t);
    const mine = await t.mutation(internal.installs.ensure, { tokenHash: await hashToken("m".repeat(64)) });
    const theirs = await t.mutation(internal.installs.ensure, { tokenHash: await hashToken("t".repeat(64)) });
    const id = await t.run(async (ctx) => {
      const storageId = await ctx.storage.store(new Blob(["not really a jpeg"], { type: "image/jpeg" }));
      return await ctx.db.insert("attachments", { installId: mine.installId, storageId, mediaType: "image/jpeg", bytes: 17 });
    });

    const found = await t.query(internal.attachments.forTurn, { installId: mine.installId, ids: [id] });
    expect(found).toHaveLength(1);
    expect(found?.[0].mediaType).toBe("image/jpeg");
    expect(await t.query(internal.attachments.forTurn, { installId: theirs.installId, ids: [id] })).toBeNull();
    expect(await t.query(internal.attachments.forTurn, { installId: mine.installId, ids: ["nonsense"] })).toBeNull();
  });
});

describe("pictures in history", () => {
  test("a message's pictures are listed by address; anything else is ignored", () => {
    const content = [
      { type: "text", text: "What gate?" },
      { type: "image", image: "https://example.convex.cloud/api/storage/abc", mediaType: "image/jpeg" },
      { type: "image", image: new URL("https://example.convex.cloud/api/storage/def") },
      { type: "image", image: "data:image/png;base64,AAAA" },
      { type: "file", data: "https://example.com/a.pdf" },
    ];
    expect(imagesIn(content)).toEqual([
      "https://example.convex.cloud/api/storage/abc",
      "https://example.convex.cloud/api/storage/def",
    ]);
    expect(imagesIn("just words")).toEqual([]);
  });
});

describe("attaching photos in the app", () => {
  const settings = [] as Awaited<ReturnType<typeof loadSettings>>;

  test("a text field gets a photo button only when asked, and keeps it when retitled", () => {
    const plain = buildComponent({ key: "input", type: "textInput" }, [], settings);
    expect(plain.ok && plain.component.attach).toBeUndefined();
    const withPhotos = buildComponent({ key: "input", type: "textInput", attach: true }, [], settings);
    expect(withPhotos.ok && withPhotos.component.attach).toBe(true);
    const existing = withPhotos.ok ? [withPhotos.component] : [];
    const retitled = buildComponent({ key: "input", type: "textInput", text: "Ask me" }, existing, settings);
    expect(retitled.ok && retitled.component).toMatchObject({ text: "Ask me", attach: true });
    const off = buildComponent({ key: "input", type: "textInput", attach: false }, existing, settings);
    expect(off.ok && off.component.attach).toBeUndefined();
  });

  test("a button can send a photo, with or without words", () => {
    const bare = buildComponent({ key: "cam", type: "button", slot: "bottomTrailing", icon: "photo", action: { kind: "sendImage" } }, [], settings);
    expect(bare.ok && bare.component.action).toEqual({ kind: "sendImage" });
    const asking = buildComponent(
      { key: "cam", type: "button", slot: "bottomTrailing", icon: "photo", action: { kind: "sendImage", text: " What is this? " } },
      [],
      settings,
    );
    expect(asking.ok && asking.component.action).toEqual({ kind: "sendImage", text: "What is this?" });
    const camera = buildComponent(
      { key: "cam", type: "button", slot: "bottomTrailing", icon: "camera", action: { kind: "sendImage", from: "camera" } },
      [],
      settings,
    );
    expect(camera.ok && camera.component.action).toEqual({ kind: "sendImage", from: "camera" });
    const odd = buildComponent(
      { key: "cam", type: "button", slot: "bottomTrailing", icon: "camera", action: { kind: "sendImage", from: "telescope" } },
      [],
      settings,
    );
    expect(odd.ok && odd.component.action).toEqual({ kind: "sendImage" });
  });

  test("a button can start and stop screen sharing", () => {
    const share = buildComponent(
      { key: "see", type: "button", slot: "top", label: "Share Screen", action: { kind: "shareScreen" } },
      [],
      settings,
    );
    expect(share.ok && share.component.action).toEqual({ kind: "shareScreen" });
  });
});
