import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { cpSync, lstatSync, mkdirSync, readdirSync, realpathSync, renameSync, rmSync } from "node:fs";
import { basename, isAbsolute, join, sep } from "node:path";
import { createBundle } from "./bundle.ts";
import { fail, messageOf } from "./failure.ts";
import { appFolder, systemDependencies } from "./system.ts";

export interface InstallHost {
  /** Throws when the app at the path is not whole. */
  readonly verify: (app: string) => void;
  /** The paths of all programs that run. */
  readonly executables: () => readonly string[];
  /** Whether the process is an install that runs. */
  readonly isInstalling: (pid: number) => boolean;
  readonly rename: (from: string, to: string) => void;
  /** Deletes a folder with all it holds. */
  readonly remove: (path: string) => void;
  /** Tells the owner what went wrong without making the install fail. */
  readonly warn: (message: string) => void;
}

const isFolder = (path: string): boolean => lstatSync(path, { throwIfNoEntry: false })?.isDirectory() ?? false;
const isPresent = (path: string): boolean => lstatSync(path, { throwIfNoEntry: false }) !== undefined;

const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

function bundleIdentifierOf(app: string): string | undefined {
  const infoFile = join(app, "Contents", "Info.plist");
  if (!isFolder(app) || !isPresent(infoFile)) return undefined;
  return execFileSync("plutil", ["-extract", "CFBundleIdentifier", "raw", "-o", "-", infoFile], {
    encoding: "utf8",
  }).trim();
}

export const systemInstallHost: InstallHost = {
  verify: (app) => {
    execFileSync("codesign", ["--verify", "--deep", "--strict", app], { stdio: "pipe" });
  },
  executables: () => execFileSync("ps", ["-axww", "-o", "comm="], { encoding: "utf8" }).split("\n"),
  isInstalling: (pid) =>
    execFileSync("ps", ["-axww", "-o", "pid=,command="], { encoding: "utf8", maxBuffer: Number.POSITIVE_INFINITY })
      .split("\n")
      .some((line) => Number.parseInt(line, 10) === pid && /\binstall\.ts\b/.test(line)),
  rename: renameSync,
  remove: (path) => rmSync(path, { recursive: true, force: true }),
  warn: console.warn,
};

/**
 * Puts a copy of the app into the folder with renames only, so the folder never holds a part of it. The older app waits
 * in a work folder named after this process, from where the next install gives it back if this one is ended. What is no
 * longer needed is renamed before it is deleted, so the rest of a deletion that stops partway is never taken for an app.
 */
export function installBundle(bundle: string, folder: string, host: InstallHost): string {
  const applications = realpathSync(folder);
  const name = basename(bundle);
  const target = join(applications, name);
  const workPrefix = `.${name}.install-`;
  const work = join(applications, `${workPrefix}${process.pid}`);
  const discardedPrefix = `.${name}.discarded-`;
  const staged = join(work, "new");
  const previousIn = (workFolder: string): string => join(workFolder, "previous");

  const identifier = bundleIdentifierOf(bundle);
  const isThisApp = (app: string): boolean => identifier !== undefined && bundleIdentifierOf(app) === identifier;

  const refuseUnlessReplaceable = (): void => {
    if (!isPresent(target)) return;
    if (!isThisApp(target)) throw new Error(`${target} is not this app, and stays as it is`);
    if (host.executables().some((path) => path.startsWith(target + sep)))
      throw new Error(`${target} is running; quit it, then install again`);
  };

  const giveBack = (previous: string): void => {
    if (!isPresent(target)) host.rename(previous, target);
    else if (!isThisApp(target)) throw new Error(`${target} is not this app`);
    else if (!isThisApp(previous)) throw new Error(`${previous} is not this app`);
  };

  const remove = (path: string): void => {
    try {
      host.remove(path);
    } catch (error) {
      host.warn(`${path} could not be deleted, the next install tries again: ${messageOf(error)}`);
    }
  };

  const discard = (workFolder: string): void => {
    const discarded = join(applications, `${discardedPrefix}${randomUUID()}`);
    try {
      host.rename(workFolder, discarded);
    } catch (error) {
      host.warn(`${workFolder} could not be renamed, the next install tries again: ${messageOf(error)}`);
      return;
    }
    remove(discarded);
  };

  const removeDiscarded = (): void => {
    for (const entry of readdirSync(applications))
      if (entry.startsWith(discardedPrefix) && uuid.test(entry.slice(discardedPrefix.length)))
        remove(join(applications, entry));
  };

  /** Discards an older app only when this app has its place. */
  const settle = (workFolder: string): void => {
    if (!isPresent(workFolder)) return;
    const previous = previousIn(workFolder);
    if (isPresent(previous)) {
      try {
        giveBack(previous);
      } catch (error) {
        const kept = `the older app is kept in ${previous}, and the next install gives it back once its place is free`;
        throw new Error(`${messageOf(error)}; ${kept}`, { cause: error });
      }
    }
    discard(workFolder);
  };

  const settleEnded = (): void => {
    for (const entry of readdirSync(applications)) {
      if (!entry.startsWith(workPrefix) || join(applications, entry) === work) continue;
      const suffix = entry.slice(workPrefix.length);
      if (!/^[1-9]\d*$/.test(suffix)) continue;
      const pid = Number(suffix);
      if (host.isInstalling(pid)) throw new Error(`another install is running, as process ${pid}`);
      settle(join(applications, entry));
    }
  };

  const replace = (): void => {
    settleEnded();
    refuseUnlessReplaceable();
    cpSync(bundle, staged, { recursive: true, verbatimSymlinks: true });
    host.verify(staged);
    // The copy and its check take time.
    refuseUnlessReplaceable();
    if (isPresent(target)) {
      host.rename(target, previousIn(work));
      // Nobody else changes it here, so only now it is certain which app was moved.
      if (!isThisApp(previousIn(work))) throw new Error(`${target} is not this app, and stays as it is`);
    }
    host.rename(staged, target);
  };

  removeDiscarded();
  settle(work);
  mkdirSync(work);
  try {
    replace();
  } catch (error) {
    try {
      settle(work);
    } catch (second) {
      throw new AggregateError([error, second], `${messageOf(error)}; ${messageOf(second)}`);
    }
    throw error;
  }
  settle(work);
  return target;
}

if (import.meta.main) {
  const [applications, ...others] = process.argv.slice(2);
  if (applications === undefined || others.length > 0 || !isAbsolute(applications))
    fail("usage: install.ts <applications folder>", 2);
  try {
    const bundle = createBundle("release", appFolder, systemDependencies());
    console.log(installBundle(bundle, applications, systemInstallHost));
  } catch (error) {
    fail(messageOf(error), 1);
  }
}
