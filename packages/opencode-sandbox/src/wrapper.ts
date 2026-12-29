#!/usr/bin/env node
import { readFileSync } from "node:fs";
import { dirname } from "node:path";
import { route, sharedServerRefusal } from "./commands.ts";
import { isExecutable, isolatedEnvironment, realOpencodeFile } from "./folder.ts";
import { readServerFile } from "./server-file.ts";

function refuse(reason: string): never {
  console.error(`opencode-sandbox: ${reason}`);
  process.exit(2);
}

function readRealOpencode(folder: string): string {
  const file = realOpencodeFile(folder);
  try {
    return readFileSync(file, "utf8");
  } catch {
    return refuse(`${file} cannot be read; opencode is started by its name inside opencode-sandbox`);
  }
}

const [, startedAs = "", ...args] = process.argv;
const folder = dirname(dirname(startedAs));

const refusal = sharedServerRefusal(args);
if (refusal !== undefined) refuse(refusal);

const environment = isolatedEnvironment(folder, process.env);
const file = readServerFile(folder);
if (file.kind === "invalid") refuse(`the server file ${file.file} needs a URL on line 1 and a password on line 2`);
const server = file.kind === "server" ? file.server : undefined;
if (server !== undefined) {
  environment.OPENCODE_SERVER_PASSWORD = server.password;
  environment.OPENCODE_PASSWORD = server.password;
}

const chosen = route(args, server?.url);
if (chosen.kind === "refuse") refuse(chosen.reason);

const realOpencode = readRealOpencode(folder);
// A failed execve ends Node with a crash report, so what can be checked is checked first.
if (!isExecutable(realOpencode)) refuse(`${realOpencode} cannot be run`);
if (process.execve === undefined) refuse(`Node ${process.version} has no process.execve; run Node 24.15.0 or later`);

// Node ignores these two signals, and an ignored signal stays ignored in the program that replaces this one.
// A signal with a handler goes back to its default there.
for (const signal of ["SIGPIPE", "SIGXFSZ"] as const) process.on(signal, () => {});
process.execve(realOpencode, [realOpencode, ...chosen.args], environment);
