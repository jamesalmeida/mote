import { internalAction } from "./_generated/server";

type Listing = { ok: boolean; status: number; models: string[] };

async function list(url: string, headers: Record<string, string>, pick: (json: any) => string[]): Promise<Listing> {
  try {
    const res = await fetch(url, { headers });
    if (!res.ok) return { ok: false, status: res.status, models: [] };
    return { ok: true, status: res.status, models: pick(await res.json()).sort() };
  } catch {
    return { ok: false, status: 0, models: [] };
  }
}

/**
 * Ask each provider which models this deployment's key can use.
 * `npx convex run providers:listModels` — doubles as a key check. Returns ids
 * only; never echoes a key.
 */
export const listModels = internalAction({
  args: {},
  handler: async (): Promise<Record<string, Listing>> => {
    const ids = (json: any) => (json.data ?? []).map((m: any) => String(m.id));
    return {
      anthropic: await list(
        "https://api.anthropic.com/v1/models?limit=100",
        { "x-api-key": process.env.ANTHROPIC_API_KEY ?? "", "anthropic-version": "2023-06-01" },
        ids,
      ),
      openai: await list("https://api.openai.com/v1/models", { Authorization: `Bearer ${process.env.OPENAI_API_KEY ?? ""}` }, ids),
      xai: await list("https://api.x.ai/v1/models", { Authorization: `Bearer ${process.env.XAI_API_KEY ?? ""}` }, ids),
      google: await list(
        "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200",
        { "x-goog-api-key": process.env.GOOGLE_API_KEY ?? "" },
        (json) => (json.models ?? []).map((m: any) => String(m.name).replace(/^models\//, "")),
      ),
    };
  },
});
