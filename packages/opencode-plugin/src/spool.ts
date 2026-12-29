/// <reference lib="es2024.string" />
import { closeSync, constants, openSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { DROP_REASONS, type DropReason, type Observation } from "./observation.ts";

const LINE_VERSION = 1;
const MAX_LINE_BYTES = 64 * 1024;
const MAX_FILE_BYTES = 1024 * 1024;
const MAX_FOLDER_BYTES = 50 * 1024 * 1024;
const INSTANCE_ID_BYTES = 6;
const SOURCES = { server: "opencode.server", tui: "opencode.tui" } as const;

export interface SpoolFiles {
  /** Fails when the file exists. */
  readonly create: (path: string) => void;
  /** Fails when the file does not exist. */
  readonly append: (path: string, line: string) => void;
  /** Leaves a file that holds any byte. */
  readonly removeIfEmpty: (path: string) => void;
  readonly folderSize: (folder: string) => number;
}

export interface SpoolOptions {
  readonly directory: string;
  readonly part: keyof typeof SOURCES;
  readonly processID: number;
  readonly now: () => number;
  readonly randomBytes: (count: number) => Uint8Array;
  readonly files: SpoolFiles;
}

/** What records observations. No function of it throws. */
export interface Recorder {
  readonly write: (observation: Observation) => void;
  readonly count: (reason: DropReason) => void;
}

export interface Spool extends Recorder {
  readonly instanceID: string;
  readonly close: () => void;
}

export function openSpool({ directory, part, processID, now, randomBytes, files }: SpoolOptions): Spool {
  const instanceID = Buffer.from(randomBytes(INSTANCE_ID_BYTES)).toString("hex");
  const source = SOURCES[part];
  const counts = new Map<DropReason, number>();
  let file: { readonly path: string; readonly bytes: number } | undefined;
  let fileStartedAt = 0;
  let droppedLines = 0;
  let closed = false;

  function count(reason: DropReason): void {
    counts.set(reason, (counts.get(reason) ?? 0) + 1);
  }

  function append(line: string): DropReason | undefined {
    try {
      if (files.folderSize(directory) > MAX_FOLDER_BYTES) return "sizeLimit";
      file ??= createFile();
      const { path, bytes } = file;
      files.append(path, line);
      const size = bytes + Buffer.byteLength(line);
      file = size > MAX_FILE_BYTES ? undefined : { path, bytes: size };
      return undefined;
    } catch {
      if (file?.bytes === 0) removeIfEmpty(file.path);
      file = undefined;
      return "writeFailed";
    }
  }

  function removeIfEmpty(path: string): void {
    try {
      files.removeIfEmpty(path);
    } catch {
      // The failed line is counted already, and an empty file left behind holds no evidence.
    }
  }

  function createFile() {
    // The reader takes a later start time as the sign that the writer has left its older files.
    fileStartedAt = Math.max(now(), fileStartedAt + 1);
    const path = join(directory, `${part}-${processID}-${instanceID}.${fileStartedAt}.jsonl`);
    files.create(path);
    return { path, bytes: 0 };
  }

  function appendCounts(): DropReason | undefined {
    for (const reason of DROP_REASONS) {
      const dropped = counts.get(reason);
      if (dropped === undefined) continue;
      droppedLines += 1;
      const id = `dropped-${instanceID}-${droppedLines}`;
      const failure = append(
        encode({ id, source, kind: "spool.dropped", at: now(), data: { count: dropped, reason } }),
      );
      if (failure !== undefined) return failure;
      counts.delete(reason);
    }
    return undefined;
  }

  function write(observation: Observation): void {
    if (closed) return;
    const line = encode(observation);
    const failure = Buffer.byteLength(line) > MAX_LINE_BYTES ? "oversized" : (appendCounts() ?? append(line));
    if (failure !== undefined) count(failure);
  }

  function close(): void {
    write({ id: `closed-${instanceID}`, source, kind: "spool.closed", at: now(), data: {} });
    closed = true;
  }

  write({ id: `opened-${instanceID}`, source, kind: "spool.opened", at: now(), data: {} });
  return { instanceID, write, count, close };
}

function encode(observation: Observation): string {
  // The reader refuses a whole line for one lone surrogate, such as half an emoji in a cut title.
  const wellFormed = (_key: string, value: unknown) => (typeof value === "string" ? value.toWellFormed() : value);
  return `${JSON.stringify({ v: LINE_VERSION, ...observation }, wellFormed)}\n`;
}

export const systemFiles: SpoolFiles = {
  create(path) {
    closeSync(openSync(path, "wx", 0o600));
  },
  append(path, line) {
    const descriptor = openSync(path, constants.O_WRONLY | constants.O_APPEND);
    try {
      writeFileSync(descriptor, line);
    } finally {
      closeSync(descriptor);
    }
  },
  removeIfEmpty(path) {
    if (statSync(path).size === 0) rmSync(path);
  },
  folderSize(folder) {
    return readdirSync(folder).reduce(
      (sum, name) => sum + (statSync(join(folder, name), { throwIfNoEntry: false })?.size ?? 0),
      0,
    );
  },
};
