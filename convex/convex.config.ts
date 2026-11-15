import { defineApp } from "convex/server";
import agent from "@convex-dev/agent/convex.config";
import rateLimiter from "@convex-dev/rate-limiter/convex.config";

const app = defineApp();
// Threads + messages: every turn is stored here, whether or not any UI shows it.
app.use(agent);
// Spend guard for the public turn endpoint.
app.use(rateLimiter);

export default app;
