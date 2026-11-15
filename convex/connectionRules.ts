/**
 * The rules for outside connections, free of network and database access so
 * they can be tested directly.
 */

export const MAX_CONNECTIONS = 5;
export const MAX_TOOLS_PER_CONNECTION = 30;
const MAX_SCHEMA_CHARS = 8_000;
const MAX_DESCRIPTION_CHARS = 1_000;
/** How much of a tool's answer goes back to the model. */
export const MAX_RESULT_CHARS = 20_000;

export type CachedTool = { name: string; description: string; inputSchema: string };

type Checked<T> = { ok: true; value: T } | { ok: false; error: string };

/**
 * Only public https endpoints. Mote's server makes the request, so a URL that
 * points back inside a private network must not be accepted.
 */
export function checkUrl(raw: string): Checked<string> {
  let url: URL;
  try {
    url = new URL(raw.trim());
  } catch {
    return { ok: false, error: "That isn't a web address." };
  }
  if (url.protocol !== "https:") return { ok: false, error: "The address must start with https://." };
  if (url.username || url.password) return { ok: false, error: "Put the token in the token field, not in the address." };

  const host = url.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  const privateHost =
    host === "localhost" ||
    host.endsWith(".localhost") ||
    host.endsWith(".local") ||
    host.endsWith(".internal") ||
    !host.includes(".") ||
    /^(127\.|10\.|192\.168\.|169\.254\.|0\.)/.test(host) ||
    /^172\.(1[6-9]|2\d|3[01])\./.test(host) ||
    host.includes(":"); // IPv6 literals: no good reason for one here
  if (privateHost) return { ok: false, error: "That address isn't reachable from Mote's server." };

  url.hash = "";
  return { ok: true, value: url.toString() };
}

/** A slug for a connection, from the label the person typed: "My Memex!" → "my_memex". */
export function slugFor(label: string): Checked<string> {
  const slug = label
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 24);
  if (!slug) return { ok: false, error: "Give the connection a name with at least one letter or number." };
  return { ok: true, value: /^[a-z]/.test(slug) ? slug : `c_${slug}`.slice(0, 24) };
}

/**
 * The name the model calls a connection's tool by. Providers accept only
 * letters, digits and underscores here, 64 characters at most.
 */
export function toolNameFor(connection: string, tool: string): string {
  const safe = tool.replace(/[^a-zA-Z0-9_]+/g, "_").replace(/^_+|_+$/g, "") || "tool";
  return `${connection}__${safe}`.slice(0, 64);
}

/** Keep what a server advertises to a size and shape that is safe to hand every model. */
export function cacheableTools(
  listed: { name: string; description?: string; inputSchema?: unknown }[],
): { tools: CachedTool[]; skipped: number } {
  const tools: CachedTool[] = [];
  let skipped = 0;
  const seen = new Set<string>();
  for (const tool of listed) {
    if (tools.length >= MAX_TOOLS_PER_CONNECTION) {
      skipped++;
      continue;
    }
    const schema = JSON.stringify(tool.inputSchema ?? { type: "object", properties: {} });
    const sanitized = toolNameFor("x", tool.name);
    if (!tool.name || schema.length > MAX_SCHEMA_CHARS || seen.has(sanitized)) {
      skipped++;
      continue;
    }
    seen.add(sanitized);
    tools.push({
      name: tool.name,
      description: (tool.description ?? "").slice(0, MAX_DESCRIPTION_CHARS),
      inputSchema: schema,
    });
  }
  return { tools, skipped };
}

/** Flatten an MCP tool result into text for the model, clipped. */
export function resultText(result: Record<string, unknown>): { ok: boolean; text: string } {
  // An older result shape carries its payload in `toolResult` instead of `content`.
  if (!("content" in result) && result.toolResult !== undefined) {
    const legacy = typeof result.toolResult === "string" ? result.toolResult : JSON.stringify(result.toolResult);
    return { ok: true, text: legacy.slice(0, MAX_RESULT_CHARS) || "(the service returned nothing)" };
  }
  const parts = Array.isArray(result.content) ? result.content : [];
  let text = parts
    .map((part) =>
      part && typeof part === "object" && (part as { type?: unknown }).type === "text"
        ? String((part as { text?: unknown }).text ?? "")
        : `[${String((part as { type?: unknown })?.type ?? "unknown")} content omitted]`,
    )
    .join("\n")
    .trim();
  if (!text && result.structuredContent !== undefined) text = JSON.stringify(result.structuredContent);
  if (text.length > MAX_RESULT_CHARS) text = `${text.slice(0, MAX_RESULT_CHARS)}\n[truncated]`;
  return { ok: result.isError !== true, text: text || "(the service returned nothing)" };
}
