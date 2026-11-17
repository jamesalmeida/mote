/* eslint-disable */
/**
 * Generated `api` utility.
 *
 * THIS CODE IS AUTOMATICALLY GENERATED.
 *
 * To regenerate, run `npx convex dev`.
 * @module
 */

import type * as apns from "../apns.js";
import type * as attachments from "../attachments.js";
import type * as canvas from "../canvas.js";
import type * as changes from "../changes.js";
import type * as connectionRules from "../connectionRules.js";
import type * as connections from "../connections.js";
import type * as device from "../device.js";
import type * as health from "../health.js";
import type * as history from "../history.js";
import type * as http from "../http.js";
import type * as identity from "../identity.js";
import type * as installs from "../installs.js";
import type * as layout from "../layout.js";
import type * as memories from "../memories.js";
import type * as migrations from "../migrations.js";
import type * as models from "../models.js";
import type * as providers from "../providers.js";
import type * as realtime from "../realtime.js";
import type * as requests from "../requests.js";
import type * as route from "../route.js";
import type * as routines from "../routines.js";
import type * as search from "../search.js";
import type * as settings from "../settings.js";
import type * as speech from "../speech.js";
import type * as turns from "../turns.js";
import type * as vocabulary from "../vocabulary.js";
import type * as voices from "../voices.js";

import type {
  ApiFromModules,
  FilterApi,
  FunctionReference,
} from "convex/server";

declare const fullApi: ApiFromModules<{
  apns: typeof apns;
  attachments: typeof attachments;
  canvas: typeof canvas;
  changes: typeof changes;
  connectionRules: typeof connectionRules;
  connections: typeof connections;
  device: typeof device;
  health: typeof health;
  history: typeof history;
  http: typeof http;
  identity: typeof identity;
  installs: typeof installs;
  layout: typeof layout;
  memories: typeof memories;
  migrations: typeof migrations;
  models: typeof models;
  providers: typeof providers;
  realtime: typeof realtime;
  requests: typeof requests;
  route: typeof route;
  routines: typeof routines;
  search: typeof search;
  settings: typeof settings;
  speech: typeof speech;
  turns: typeof turns;
  vocabulary: typeof vocabulary;
  voices: typeof voices;
}>;

/**
 * A utility for referencing Convex functions in your app's public API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = api.myModule.myFunction;
 * ```
 */
export declare const api: FilterApi<
  typeof fullApi,
  FunctionReference<any, "public">
>;

/**
 * A utility for referencing Convex functions in your app's internal API.
 *
 * Usage:
 * ```js
 * const myFunctionReference = internal.myModule.myFunction;
 * ```
 */
export declare const internal: FilterApi<
  typeof fullApi,
  FunctionReference<any, "internal">
>;

export declare const components: {
  agent: import("@convex-dev/agent/_generated/component.js").ComponentApi<"agent">;
  rateLimiter: import("@convex-dev/rate-limiter/_generated/component.js").ComponentApi<"rateLimiter">;
};
