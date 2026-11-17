import { describe, expect, test } from "vitest";
import { buildAction, checkTemplate } from "./layout";
import type { SettingView } from "./settings";
import {
  capabilityFrom,
  COMMAND_NAMES,
  describeVocabulary,
  EVERYTHING,
  LIST_LOOKS,
  PART_NAMES,
  PARTS,
  SOURCE_NAMES,
  sourceSpec,
} from "./vocabulary";

const settings: SettingView[] = [
  { key: "model", label: "AI model", kind: "choice", value: "a", custom: false, options: [{ value: "a", label: "A" }] },
];

describe("the registry", () => {
  test("every source's own rows, taps and swipes are valid by the same rules the model is held to", () => {
    for (const name of SOURCE_NAMES) {
      const source = sourceSpec(name);
      for (const [part, template] of Object.entries(source.row ?? {})) {
        expect(checkTemplate(template, source.fields, `${name} row.${part}`)).toMatchObject({ ok: true });
      }
      for (const action of [source.tap, ...(source.swipe ?? []).map((s) => s.action)].filter(Boolean)) {
        expect(buildAction(action, { existing: [], settings }, source.fields)).toMatchObject({ ok: true });
      }
      const needs = LIST_LOOKS[source.look].needs.filter((field) => !(field in source.fields));
      expect(needs, `${name}'s look`).toEqual([]);
    }
  });

  test("containers are the only parts things can sit inside", () => {
    for (const name of PART_NAMES) {
      const where = PARTS[name].where;
      if (where === "floating") continue;
      for (const container of where.in) expect((PARTS as Record<string, { container?: boolean }>)[container]?.container, `${name} in ${container}`).toBe(true);
    }
  });

  test("the prompt names every part, source and command, and only those the app can draw", () => {
    const all = describeVocabulary();
    for (const name of [...PART_NAMES, ...SOURCE_NAMES, ...COMMAND_NAMES]) expect(all).toContain(`- ${name}:`);
    const some = describeVocabulary({ parts: ["button", "panel"], sources: ["chat"], commands: [] });
    expect(some).toContain("- button:");
    expect(some).not.toContain("- slider:");
    expect(some).not.toContain("- memories:");
    expect(some).not.toContain("Commands for run");
    expect(some).not.toContain("- run:");
  });
});

describe("what the app says it can draw", () => {
  test("absent means everything; unknown names are dropped", () => {
    expect(capabilityFrom(undefined)).toEqual(EVERYTHING);
    expect(capabilityFrom({ parts: ["button", "hologram"], sources: ["chat"], commands: [] })).toEqual({ parts: ["button"], sources: ["chat"], commands: [] });
  });
});
