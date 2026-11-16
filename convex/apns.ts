"use node";

import { createPrivateKey, sign } from "node:crypto";
import { connect } from "node:http2";
import { v } from "convex/values";
import { internalAction } from "./_generated/server";

/**
 * Sending to Apple's push service, which is how Mote reaches a phone it is
 * not open on. This file runs in Node because Apple only speaks HTTP/2.
 *
 * The signing key is Convex environment: `APNS_KEY` (the .p8's contents, as
 * the PEM or just its base64 body), `APNS_KEY_ID` and `APNS_TEAM_ID`. Without
 * them every send reports `no_key` and nothing else changes.
 */

/** The app a notification is for. */
const TOPIC = "com.gsv.mote";
/** Apple asks that a signed token be reused for a while and not be older than an hour. */
const TOKEN_LIFE_MS = 30 * 60_000;
const SEND_TIMEOUT_MS = 10_000;

let cached: { token: string; made: number } | null = null;

function providerToken(now: number): string | null {
  if (cached && now - cached.made < TOKEN_LIFE_MS) return cached.token;
  const key = process.env.APNS_KEY;
  const keyId = process.env.APNS_KEY_ID;
  const teamId = process.env.APNS_TEAM_ID;
  if (!key || !keyId || !teamId) return null;
  const part = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const unsigned = `${part({ alg: "ES256", kid: keyId })}.${part({ iss: teamId, iat: Math.floor(now / 1000) })}`;
  const privateKey = key.includes("BEGIN")
    ? createPrivateKey(key)
    : createPrivateKey({ key: Buffer.from(key, "base64"), format: "der", type: "pkcs8" });
  const signature = sign("sha256", Buffer.from(unsigned), { key: privateKey, dsaEncoding: "ieee-p1363" });
  cached = { token: `${unsigned}.${signature.toString("base64url")}`, made: now };
  return cached.token;
}

export type Sent =
  | { ok: true }
  /** `gone` means Apple no longer knows this device token: stop sending to it. */
  | { ok: false; reason: string; gone: boolean };

/**
 * One notification to one device. `payload` is the JSON Apple expects, as
 * text. `kind` is "alert" for something the person sees and "background" for
 * a silent nudge that wakes the app. Never throws.
 */
export const send = internalAction({
  args: {
    deviceToken: v.string(),
    /** Which of Apple's two services issued the token: builds run from Xcode use the sandbox. */
    sandbox: v.boolean(),
    kind: v.union(v.literal("alert"), v.literal("background")),
    payload: v.string(),
    /** Notifications sharing this replace one another on the phone. */
    collapseId: v.optional(v.string()),
  },
  handler: async (_ctx, args): Promise<Sent> => {
    let authorization: string | null;
    try {
      authorization = providerToken(Date.now());
    } catch {
      return { ok: false, reason: "bad_key", gone: false };
    }
    if (!authorization) return { ok: false, reason: "no_key", gone: false };
    if (!/^[0-9a-f]{32,200}$/i.test(args.deviceToken)) return { ok: false, reason: "BadDeviceToken", gone: true };

    const host = args.sandbox ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com";
    return await new Promise<Sent>((resolve) => {
      const client = connect(host);
      let settled = false;
      const finish = (result: Sent) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        client.close();
        resolve(result);
      };
      const timer = setTimeout(() => finish({ ok: false, reason: "timeout", gone: false }), SEND_TIMEOUT_MS);
      client.on("error", () => finish({ ok: false, reason: "unreachable", gone: false }));

      const request = client.request({
        ":method": "POST",
        ":path": `/3/device/${args.deviceToken}`,
        authorization: `bearer ${authorization}`,
        "apns-topic": TOPIC,
        "apns-push-type": args.kind,
        // A silent nudge must be sent at low priority or Apple refuses it.
        "apns-priority": args.kind === "background" ? "5" : "10",
        // Worth delivering for an hour; after that it would only confuse.
        "apns-expiration": String(Math.floor(Date.now() / 1000) + 3600),
        ...(args.collapseId ? { "apns-collapse-id": args.collapseId.slice(0, 64) } : {}),
        "content-type": "application/json",
      });
      let status = 0;
      let body = "";
      request.on("response", (headers) => {
        status = Number(headers[":status"] ?? 0);
      });
      request.on("data", (chunk) => {
        body += chunk;
      });
      request.on("end", () => {
        if (status === 200) return finish({ ok: true });
        let reason = `status_${status}`;
        try {
          reason = (JSON.parse(body) as { reason?: string }).reason ?? reason;
        } catch {
          // Apple always sends JSON with a failure; anything else is reported by its status.
        }
        // A key Apple refuses should be tried afresh next time, not served from the cache.
        if (status === 403) cached = null;
        finish({ ok: false, reason, gone: status === 410 || reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic" });
      });
      request.on("error", () => finish({ ok: false, reason: "unreachable", gone: false }));
      request.end(args.payload);
    });
  },
});
