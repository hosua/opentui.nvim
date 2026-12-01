// A small validated JSON store in the app's nvim state dir. Everything read back is
// checked against the schema: a hand-edited or half-written file must never stop a UI
// from starting.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { settingsPath } from "./truecolor.ts";

type Env = Record<string, string | undefined>;

/** field name -> the typeof its value must have (booleans, numbers, strings). */
export type Schema = Record<string, "boolean" | "number" | "string">;

/** The shared base: every app remembers the truecolor choice. */
export const BASE_SCHEMA = { truecolor: "boolean" } as const satisfies Schema;

export function loadSettings<T extends Record<string, unknown> = { truecolor?: boolean }>(
  app: string,
  schema: Schema = BASE_SCHEMA,
  env: Env = process.env,
): Partial<T> {
  let raw: unknown;
  try {
    raw = JSON.parse(readFileSync(settingsPath(app, env), "utf8"));
  } catch {
    return {};
  }
  const out: Record<string, unknown> = {};
  if (raw && typeof raw === "object") {
    for (const [k, t] of Object.entries(schema)) {
      const v = (raw as Record<string, unknown>)[k];
      if (typeof v === t) out[k] = v;
    }
  }
  return out as Partial<T>;
}

export function saveSettings(app: string, s: Record<string, unknown>, env: Env = process.env): void {
  const path = settingsPath(app, env);
  try {
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, `${JSON.stringify(s)}\n`);
  } catch (e) {
    throw new Error(`could not save the options to ${path}: ${e instanceof Error ? e.message : String(e)}`);
  }
}
