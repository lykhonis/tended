import { execFile } from "node:child_process";
import { setTimeout as sleep } from "node:timers/promises";
import { promisify } from "node:util";
import { field, text } from "../../src/map.ts";

const run = promisify(execFile);

interface Call {
  readonly params?: Readonly<Record<string, string>>;
  readonly body?: object;
}

export const seconds = (milliseconds: number): string => `${(milliseconds / 1000).toFixed(1)} s`;

export async function until<Value>(
  what: string,
  probe: () => Value | undefined | Promise<Value | undefined>,
  limit = 15_000,
) {
  const deadline = Date.now() + limit;
  while (true) {
    const value = await probe();
    if (value !== undefined) return value;
    if (Date.now() >= deadline) throw new Error(`no ${what} within ${seconds(limit)}`);
    await sleep(200);
  }
}

export function needText(value: unknown, ...path: readonly string[]): string {
  const found = text(field(value, ...path));
  if (found === undefined) throw new Error(`opencode's answer has no text ${path.join(".")}: ${JSON.stringify(value)}`);
  return found;
}

export function needNumber(value: unknown, ...path: readonly string[]): number {
  const found = field(value, ...path);
  if (typeof found !== "number") throw new Error(`opencode's answer has no number ${path.join(".")}`);
  return found;
}

export function needList(value: unknown, ...path: readonly string[]): readonly unknown[] {
  const found = field(value, ...path);
  if (!Array.isArray(found)) throw new Error(`opencode's answer has no list ${path.join(".")}`);
  return found;
}

export async function api(operation: string, { params = {}, body }: Call = {}): Promise<unknown> {
  const given = Object.entries(params).flatMap(([name, value]) => ["--param", `${name}=${value}`]);
  const data = body === undefined ? [] : ["--data", JSON.stringify(body)];
  const { stdout } = await run("opencode", ["api", operation, ...given, ...data], {
    maxBuffer: Number.POSITIVE_INFINITY,
  });
  return stdout.trim() === "" ? undefined : JSON.parse(stdout);
}

export async function createSession(directory: string, title?: string): Promise<unknown> {
  return field(await api("session.create", { body: { location: { directory }, title } }), "data");
}

export async function pluginWithStatus(
  plugin: string,
  location: string,
  status: "active" | "failed",
): Promise<unknown> {
  let added: readonly unknown[] = [];
  const probe = async () => {
    const entries = needList(await api("plugin.list", { params: { "location[directory]": location } }), "data");
    added = entries.filter((entry) => field(entry, "source", "type") !== "builtin");
    return added.find(
      (entry) => field(entry, "source", "path") === plugin && field(entry, "state", "status") === status,
    );
  };
  return until(`${status} plugin in ${location}`, probe).catch((error: Error) => {
    throw new Error(`${error.message}; opencode lists beside its own plugins ${JSON.stringify(added)}`);
  });
}
