import {
  accessSync,
  constants,
  mkdirSync,
  mkdtempSync,
  realpathSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const wrapper = fileURLToPath(new URL("./wrapper.ts", import.meta.url));

export const realOpencodeFile = (folder: string): string => join(folder, "real-opencode");

export function isExecutable(file: string): boolean {
  try {
    accessSync(file, constants.X_OK);
    return statSync(file).isFile();
  } catch {
    return false;
  }
}

export function findOpencode(path: string): string | undefined {
  return path
    .split(":")
    .map((folder) => resolve(folder, "opencode"))
    .find(isExecutable);
}

export function createFolder(realOpencode: string): string {
  const folder = realpathSync(mkdtempSync(join(tmpdir(), "ocs.")));
  for (const name of ["bin", "home", "tmp", "config", "data", "state", "cache"]) mkdirSync(join(folder, name));
  symlinkSync(wrapper, join(folder, "bin", "opencode"));
  writeFileSync(realOpencodeFile(folder), realOpencode);
  return folder;
}

export function isolatedEnvironment(folder: string, inherited: NodeJS.ProcessEnv): NodeJS.ProcessEnv {
  return {
    ...Object.fromEntries(Object.entries(inherited).filter(([name]) => !name.startsWith("OPENCODE_"))),
    HOME: join(folder, "home"),
    TMPDIR: join(folder, "tmp"),
    XDG_CONFIG_HOME: join(folder, "config"),
    XDG_DATA_HOME: join(folder, "data"),
    XDG_STATE_HOME: join(folder, "state"),
    XDG_CACHE_HOME: join(folder, "cache"),
  };
}
