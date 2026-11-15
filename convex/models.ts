import { createAnthropic } from "@ai-sdk/anthropic";
import { createGoogleGenerativeAI } from "@ai-sdk/google";
import { createOpenAI } from "@ai-sdk/openai";
import { createXai } from "@ai-sdk/xai";
import type { Config } from "@convex-dev/agent";

/**
 * Every model is addressed as `provider:modelId`, e.g. `anthropic:claude-opus-5-5`.
 * Any id the provider serves is accepted, so trying a new model needs no code
 * change. `npx convex run providers:listModels` shows what each key can use.
 */
export const PROVIDERS = ["anthropic", "openai", "xai", "google"] as const;
export type Provider = (typeof PROVIDERS)[number];

/** Used when a spec names only a provider (`"openai"`), and for the app default. */
export const DEFAULT_MODEL_FOR: Record<Provider, string> = {
  anthropic: "claude-opus-5-5",
  openai: "gpt-6.1-sol",
  xai: "grok-4.7",
  // Not gemini-3.8-flash: as of 2026-11-14 it never answers on the
  // generateContent API this SDK uses (Google points to its Interactions API).
  google: "gemini-3.5-flash",
};

export const DEFAULT_MODEL_SPEC = `anthropic:${DEFAULT_MODEL_FOR.anthropic}`;

/**
 * The models a person can switch between by asking. Each one has been run
 * through a real turn on this backend; add an entry only after doing the same.
 * `name` is how Mote says it out loud.
 */
export const CATALOG = [
  { spec: "anthropic:claude-opus-5-5", name: "Claude Opus 5.5", maker: "Anthropic" },
  { spec: "anthropic:claude-sonnet-5-5", name: "Claude Sonnet 5.5", maker: "Anthropic" },
  { spec: "anthropic:claude-haiku-5-5", name: "Claude Haiku 5.5", maker: "Anthropic" },
  { spec: "openai:gpt-6.1-sol", name: "GPT 6.1 Sol", maker: "OpenAI" },
  { spec: "xai:grok-4.7", name: "Grok 4.7", maker: "xAI" },
  { spec: "google:gemini-3.5-flash", name: "Gemini 3.5 Flash", maker: "Google" },
] as const;

export type CatalogSpec = (typeof CATALOG)[number]["spec"];
export const CATALOG_SPECS = CATALOG.map((m) => m.spec) as [CatalogSpec, ...CatalogSpec[]];

/** Spoken name for a spec; falls back to the raw model id for off-catalog models. */
export function spokenName(spec: string): string {
  return CATALOG.find((m) => m.spec === spec)?.name ?? spec.slice(spec.indexOf(":") + 1);
}

/** The model type the agent component accepts. */
type LanguageModel = NonNullable<Config["languageModel"]>;

export type ResolvedModel = {
  spec: string;
  provider: Provider;
  modelId: string;
  model: LanguageModel;
};

export class UnknownModelError extends Error {}

function requireKey(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set on this Convex deployment`);
  return value;
}

/** Turn `provider[:modelId]` into a callable model. Keys come from Convex env only. */
export function resolveModel(spec: string | undefined): ResolvedModel {
  const raw = (spec ?? DEFAULT_MODEL_SPEC).trim();
  const split = raw.indexOf(":");
  const providerName = (split === -1 ? raw : raw.slice(0, split)).toLowerCase();
  if (!(PROVIDERS as readonly string[]).includes(providerName)) {
    throw new UnknownModelError(`Unknown provider "${providerName}". Use one of: ${PROVIDERS.join(", ")}.`);
  }
  const provider = providerName as Provider;
  const modelId = (split === -1 ? "" : raw.slice(split + 1).trim()) || DEFAULT_MODEL_FOR[provider];

  let model: LanguageModel;
  switch (provider) {
    case "anthropic":
      model = createAnthropic({ apiKey: requireKey("ANTHROPIC_API_KEY") })(modelId);
      break;
    case "openai":
      model = createOpenAI({ apiKey: requireKey("OPENAI_API_KEY") })(modelId);
      break;
    case "xai":
      model = createXai({ apiKey: requireKey("XAI_API_KEY") })(modelId);
      break;
    case "google":
      model = createGoogleGenerativeAI({ apiKey: requireKey("GOOGLE_API_KEY") })(modelId);
      break;
  }
  return { spec: `${provider}:${modelId}`, provider, modelId, model };
}
