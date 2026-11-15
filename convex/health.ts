import { query } from "./_generated/server";

/** Liveness check: `npx convex run health:ping`. */
export const ping = query({
  args: {},
  handler: async () => ({ ok: true, app: "mote" }),
});
