import { readFileSync } from "node:fs";
import { dirname, isAbsolute, join } from "node:path";
import { fileURLToPath } from "node:url";
import { field, text } from "./map.ts";

export const PLUGIN_ID = "tracker-recorder";

const PROBLEMS = {
  missing: "does not exist, and the plugin has no option spoolDirectory",
  notJSON: "is not JSON",
  wrongShape: "does not give spoolDirectory and version as text",
  notAbsolute: "does not give spoolDirectory as an absolute path",
};

export class InstallFileError extends Error {
  override readonly name = "InstallFileError";
  readonly code: keyof typeof PROBLEMS;

  constructor(code: keyof typeof PROBLEMS, path: string) {
    super(`The install file ${path} ${PROBLEMS[code]}`);
    this.code = code;
  }
}

export interface InstallSource {
  readonly path: string;
  readonly options: Readonly<Record<string, unknown>>;
  /** Gives nothing when there is no file. */
  readonly readFile: (path: string) => string | undefined;
}

export function installFilePath(): string {
  return join(dirname(fileURLToPath(import.meta.url)), "..", "install.json");
}

export function readSpoolDirectory({ path, options, readFile }: InstallSource): string {
  const content = readFile(path);
  if (content === undefined && options.spoolDirectory === undefined) throw new InstallFileError("missing", path);

  const install = content === undefined ? undefined : parse(content, path);
  const spoolDirectory = text(content === undefined ? options.spoolDirectory : field(install, "spoolDirectory"));
  const hasVersion = content === undefined || text(field(install, "version")) !== undefined;
  if (spoolDirectory === undefined || !hasVersion) throw new InstallFileError("wrongShape", path);
  if (!isAbsolute(spoolDirectory)) throw new InstallFileError("notAbsolute", path);
  return spoolDirectory;
}

export function readFileIfPresent(path: string): string | undefined {
  try {
    return readFileSync(path, "utf8");
  } catch (error) {
    if (error instanceof Error && "code" in error && error.code === "ENOENT") return undefined;
    throw error;
  }
}

function parse(content: string, path: string): unknown {
  try {
    return JSON.parse(content);
  } catch {
    throw new InstallFileError("notJSON", path);
  }
}
