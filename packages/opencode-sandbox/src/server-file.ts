import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export interface Server {
  readonly url: string;
  readonly password: string;
}

export type ServerFile =
  | { readonly kind: "none" }
  | { readonly kind: "server"; readonly server: Server }
  | { readonly kind: "invalid"; readonly file: string };

const serverFile = (folder: string): string => join(folder, "server");

export function writeServerFile(folder: string, { url, password }: Server): void {
  writeFileSync(serverFile(folder), `${url}\n${password}\n`);
}

/** Where opencode registers its background service, so a program that looks for the service finds this server. */
export function registerServer(folder: string, { url, password }: Server, pid: number | undefined): void {
  const state = join(folder, "state", "opencode");
  mkdirSync(state, { recursive: true });
  writeFileSync(join(state, "service.json"), `${JSON.stringify({ url, pid, password })}\n`, { mode: 0o600 });
}

export function readServerFile(folder: string): ServerFile {
  const file = serverFile(folder);
  if (!existsSync(file)) return { kind: "none" };
  const [url, password] = readLines(file);
  return url && password ? { kind: "server", server: { url, password } } : { kind: "invalid", file };
}

function readLines(file: string): readonly string[] {
  try {
    return readFileSync(file, "utf8")
      .split("\n")
      .map((line) => line.trim());
  } catch {
    return [];
  }
}
