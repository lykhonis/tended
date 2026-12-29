import assert from "node:assert/strict";
import { execFile, spawn } from "node:child_process";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  truncateSync,
  utimesSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { readServerFile } from "../../../opencode-sandbox/src/server-file.ts";
import { field, text } from "../../src/map.ts";
import { DROP_REASONS, type DropReason, type ServerObservation, type SpoolObservation } from "../../src/observation.ts";
import { PAGE_SIZE } from "../../src/sessions.ts";
import { proofFolders, sandboxFolder } from "./proof-setup.ts";

const CROWD = PAGE_SIZE + 10;
const SAVED_CROWD = 3;
const SAVE_OPTION = "--save-fixtures";
const SIGNS_OF_LIFE_MS = 70_000;
const MAPPING_FAILURES: readonly DropReason[] = ["unexpectedEvent", "callFailed"];

const run = promisify(execFile);
const sandbox = sandboxFolder();
const folders = proofFolders(sandbox);
const [one, two, three] = folders.locations;

type Observation = ServerObservation | SpoolObservation;
type Kind = Observation["kind"];
type OfKind<Name extends Kind> = Observation & { readonly kind: Name };

interface Line {
  readonly raw: string;
  readonly observation: Observation;
}

interface Writer {
  readonly name: string;
  readonly processID: number;
  readonly lines: readonly Line[];
}

interface Call {
  readonly params?: Readonly<Record<string, string>>;
  readonly body?: object;
}

const seconds = (milliseconds: number): string => `${(milliseconds / 1000).toFixed(1)} s`;

async function until<Value>(what: string, probe: () => Value | undefined | Promise<Value | undefined>, limit = 15_000) {
  const deadline = Date.now() + limit;
  while (true) {
    const value = await probe();
    if (value !== undefined) return value;
    if (Date.now() >= deadline) throw new Error(`no ${what} within ${seconds(limit)}`);
    await sleep(200);
  }
}

function needText(value: unknown, ...path: readonly string[]): string {
  const found = text(field(value, ...path));
  if (found === undefined) throw new Error(`opencode's answer has no text ${path.join(".")}: ${JSON.stringify(value)}`);
  return found;
}

function needNumber(value: unknown, ...path: readonly string[]): number {
  const found = field(value, ...path);
  if (typeof found !== "number") throw new Error(`opencode's answer has no number ${path.join(".")}`);
  return found;
}

function needList(value: unknown, ...path: readonly string[]): readonly unknown[] {
  const found = field(value, ...path);
  if (!Array.isArray(found)) throw new Error(`opencode's answer has no list ${path.join(".")}`);
  return found;
}

const isText = (value: unknown): boolean => typeof value === "string";
const isInteger = (value: unknown): boolean => Number.isSafeInteger(value);
const isOneOf =
  (...allowed: readonly string[]) =>
  (value: unknown): boolean =>
    allowed.some((name) => name === value);

const request = { requestID: isText, type: isOneOf("permission", "form") };
const dataOf: Readonly<Record<Kind, Readonly<Record<string, (value: unknown) => boolean>>>> = {
  "session.seen": { directory: isText, projectID: isText, parentID: isText, title: isText, createdAt: isInteger },
  "session.removed": {},
  "prompt.sent": { messageID: isText, automation: (value) => typeof value === "boolean" },
  "run.started": {},
  "run.alive": {},
  "run.ended": { outcome: isOneOf("succeeded", "failed", "interrupted") },
  "response.finished": { outputTokens: isInteger },
  "owner.asked": request,
  "owner.answered": request,
  "result.viewed": { finishedAt: isInteger },
  "spool.opened": {},
  "spool.closed": {},
  "spool.dropped": { count: isInteger, reason: isOneOf(...DROP_REASONS) },
};
const isKind = (value: unknown): value is Kind => typeof value === "string" && Object.hasOwn(dataOf, value);

function isObservation(value: unknown): value is Observation {
  const kind = field(value, "kind");
  const data = field(value, "data");
  if (!isKind(kind) || typeof data !== "object" || data === null) return false;
  const checks = dataOf[kind];
  const names = kind === "session.seen" ? Object.keys(data) : Object.keys(checks);
  return (
    field(value, "v") === 1 &&
    field(value, "source") === "opencode.server" &&
    isText(field(value, "id")) &&
    isInteger(field(value, "at")) &&
    isText(field(value, "sessionID")) !== kind.startsWith("spool.") &&
    names.length === Object.keys(data).length &&
    names.every((name) => checks[name]?.(field(data, name)) === true)
  );
}

function readObservation(raw: string, file: string): Observation {
  const value: unknown = JSON.parse(raw);
  if (!isObservation(value)) throw new Error(`${file} holds a line that is no observation: ${raw}`);
  return value;
}

async function api(operation: string, { params = {}, body }: Call = {}): Promise<unknown> {
  const given = Object.entries(params).flatMap(([name, value]) => ["--param", `${name}=${value}`]);
  const data = body === undefined ? [] : ["--data", JSON.stringify(body)];
  const { stdout } = await run("opencode", ["api", operation, ...given, ...data], {
    maxBuffer: Number.POSITIVE_INFINITY,
  });
  return stdout.trim() === "" ? undefined : JSON.parse(stdout);
}

async function createSession(directory: string, title?: string): Promise<unknown> {
  return field(await api("session.create", { body: { location: { directory }, title } }), "data");
}

async function getSession(sessionID: string): Promise<unknown> {
  return field(await api("session.get", { params: { sessionID } }), "data");
}

async function rename(sessionID: string, title: string): Promise<void> {
  await api("session.update", { params: { sessionID }, body: { title } });
}

async function send(sessionID: string, prompt: string): Promise<{ messageID: string; at: number }> {
  const answer = await api("session.prompt", { params: { sessionID }, body: { text: prompt } });
  return { messageID: needText(answer, "data", "id"), at: needNumber(answer, "data", "time", "created") };
}

function isBusy(session: unknown): boolean {
  return Number(field(session, "time", "busy") ?? 0) > Number(field(session, "time", "idle") ?? 0);
}

async function finished(sessionID: string, promptedAt: number, limit?: number): Promise<unknown> {
  const probe = async () => {
    const session = await getSession(sessionID);
    const wasStarted = Number(field(session, "time", "busy") ?? 0) >= promptedAt;
    return wasStarted && !isBusy(session) ? session : undefined;
  };
  return until(`end of the run of ${sessionID}`, probe, limit);
}

async function isActive(sessionID: string): Promise<boolean> {
  return field(await api("session.active"), "data", sessionID) !== undefined;
}

async function promptResult(prompt: string): Promise<object> {
  const sessionID = needText(await createSession(one, "Same prompt"), "id");
  const { at } = await send(sessionID, prompt);
  const session = await finished(sessionID, at);
  const messages = needList(await api("session.message.list", { params: { sessionID, order: "asc" } }), "data");
  return {
    outcome: field(session, "outcome"),
    messages: messages.map((message) => ({
      type: field(message, "type"),
      finish: field(message, "finish"),
      text: field(message, "text"),
      content: field(message, "content"),
    })),
  };
}

async function pluginWithStatus(location: string, status: "active" | "failed"): Promise<unknown> {
  let added: readonly unknown[] = [];
  const probe = async () => {
    const entries = needList(await api("plugin.list", { params: { "location[directory]": location } }), "data");
    added = entries.filter((entry) => field(entry, "source", "type") !== "builtin");
    return added.find(
      (entry) => field(entry, "source", "path") === folders.plugin && field(entry, "state", "status") === status,
    );
  };
  return until(`${status} plugin in ${location}`, probe).catch((error: Error) => {
    throw new Error(`${error.message}; opencode lists beside its own plugins ${JSON.stringify(added)}`);
  });
}

function touchPlugin(): void {
  const now = new Date();
  utimesSync(join(folders.plugin, "src", "index.ts"), now, now);
}

const pidFile = join(sandbox, "server.pid");
const serverProcess = (): number => Number(readFileSync(pidFile, "utf8"));

function hasEnded(processID: number): boolean {
  try {
    process.kill(processID, 0);
    return false;
  } catch {
    return true;
  }
}

async function stopServer(): Promise<void> {
  const processID = serverProcess();
  const { stdout } = await run("ps", ["-E", "-ww", "-o", "command=", "-p", String(processID)]);
  assert.ok(`${stdout.trim()} `.includes(` TRACKER_SANDBOX=${sandbox} `), `${processID} is not the sandbox's server`);
  process.kill(processID, "SIGTERM");
  await until("end of the server", () => hasEnded(processID) || undefined);
}

async function startServer(): Promise<number> {
  const file = readServerFile(sandbox);
  if (file.kind !== "server") throw new Error("the sandbox names no server");
  const log = openSync(join(sandbox, "server.log"), "a");
  const startedAt = Date.now();
  const server = spawn("opencode", ["serve", "--hostname", "127.0.0.1", "--port", new URL(file.server.url).port], {
    stdio: ["ignore", log, log],
  });
  server.unref();
  writeFileSync(pidFile, `${server.pid}\n`);
  const answers = () =>
    api("session.list").then(
      () => true,
      () => undefined,
    );
  await until("answer of the server", answers, 30_000);
  return startedAt;
}

async function restartServer(): Promise<number> {
  await stopServer();
  return startServer();
}

function readLines(file: string): readonly Line[] {
  const raws = readFileSync(join(folders.spool, file), "utf8").split("\n");
  assert.equal(raws.pop(), "", `${file} ends in a line that was cut off`);
  return raws.map((raw) => ({ raw, observation: readObservation(raw, file) }));
}

function readWriters(): readonly Writer[] {
  const writers = new Map<string, Line[]>();
  const files = readdirSync(folders.spool)
    .map((file) => ({ file, match: file.match(/^(server-\d+-[0-9a-f]{12})\.(\d+)\.jsonl$/) }))
    .sort((left, right) => Number(left.match?.[2]) - Number(right.match?.[2]));
  for (const { file, match } of files) {
    const name = match?.[1];
    if (name === undefined) throw new Error(`unexpected file in the spool: ${file}`);
    writers.set(name, [...(writers.get(name) ?? []), ...readLines(file)]);
  }
  return [...writers].map(([name, lines]) => ({ name, processID: Number(name.split("-")[1]), lines }));
}

function openedAt({ name, lines }: Writer): number {
  const [first] = lines;
  assert.equal(first?.observation.kind, "spool.opened", `the first line of ${name}`);
  return first.observation.at;
}

const lastLine = ({ lines }: Writer): Observation | undefined => lines.at(-1)?.observation;
const isClosed = (writer: Writer): boolean => lastLine(writer)?.kind === "spool.closed";
const writersOfThisServer = () => readWriters().filter(({ processID }) => processID === serverProcess());
const liveWriters = () => writersOfThisServer().filter((writer) => !isClosed(writer));

async function liveInstances(count: number): Promise<readonly Writer[]> {
  return until(`${count} live instances`, () => {
    const live = liveWriters();
    return live.length === count ? live : undefined;
  });
}

const signsOfLife = ({ lines }: Writer, sessionID: string): readonly Observation[] =>
  lines
    .map(({ observation }) => observation)
    .filter((observation) => observation.kind === "run.alive" && observation.sessionID === sessionID);

const isOfKind =
  <Name extends Kind>(kind: Name) =>
  (observation: Observation): observation is OfKind<Name> =>
    observation.kind === kind;

function stored(): readonly Observation[] {
  const byID = new Map<string, Observation>();
  for (const { lines } of readWriters())
    for (const { observation } of lines) if (!byID.has(observation.id)) byID.set(observation.id, observation);
  return [...byID.values()].sort((left, right) => left.at - right.at || (left.id < right.id ? -1 : 1));
}

function recorded<Name extends Kind>(kind: Name, sessionID: string): readonly OfKind<Name>[] {
  return stored()
    .filter(isOfKind(kind))
    .filter((observation) => "sessionID" in observation && observation.sessionID === sessionID);
}

async function recordedTimes<Name extends Kind>(kind: Name, sessionID: string, times: number) {
  const probe = () => {
    const found = recorded(kind, sessionID);
    return found.length >= times ? found : undefined;
  };
  const found = await until(`${times} ${kind} for ${sessionID}`, probe);
  assert.equal(found.length, times, `${kind} for ${sessionID}`);
  return found;
}

async function lastRecorded<Name extends Kind>(kind: Name, sessionID: string, times: number) {
  const last = (await recordedTimes(kind, sessionID, times)).at(-1);
  if (last === undefined) throw new Error(`no ${kind} for ${sessionID}`);
  return last;
}

// An instance writes in the order of the events, so what came before this session is in every file with it.
async function settle(): Promise<void> {
  const sessionID = needText(await createSession(one, "Settled"), "id");
  await until("last event in every live file", () => {
    const live = liveWriters();
    const reached = live.every(({ lines }) =>
      lines.some(({ observation }) => "sessionID" in observation && observation.sessionID === sessionID),
    );
    return (live.length > 0 && reached) || undefined;
  });
}

function droppedBy({ lines }: Writer, reason: DropReason, since: number): number {
  return lines
    .map(({ observation }) => observation)
    .filter(isOfKind("spool.dropped"))
    .filter(({ at, data }) => at >= since && data.reason === reason)
    .reduce((sum, { data }) => sum + data.count, 0);
}

function assertNothingDropped(reasons: readonly DropReason[], since: number): void {
  for (const writer of readWriters())
    for (const reason of reasons)
      assert.equal(droppedBy(writer, reason, since), 0, `${reason} counted by ${writer.name}`);
}

async function loading(): Promise<string> {
  const waits: string[] = [];
  for (const location of [one, two]) {
    const askedAt = Date.now();
    const entry = await pluginWithStatus(location, "active");
    waits.push(seconds(Date.now() - askedAt));
    assert.deepEqual(field(entry, "source"), { type: "local", path: folders.plugin });
    assert.deepEqual([field(entry, "features", "server"), field(entry, "features", "tui")], [true, true]);
  }
  const live = await liveInstances(2);
  live.forEach(openedAt);
  return `active in 2 locations after ${waits.join(" and ")} with server and tui, source local at the plugin folder, 2 files start with spool.opened`;
}

async function answerPermission(sessionID: string, asked: number): Promise<string> {
  const { data } = await lastRecorded("owner.asked", sessionID, asked);
  const requests = needList(await api("session.permission.list", { params: { sessionID } }), "data");
  const requestID = needText(requests[0], "id");
  assert.deepEqual(data, { requestID, type: "permission" });
  await api("session.permission.reply", { params: { sessionID, requestID }, body: { decision: "once" } });
  assert.deepEqual((await lastRecorded("owner.answered", sessionID, asked)).data, { requestID, type: "permission" });
  return requestID;
}

async function answerForm(sessionID: string, asked: number): Promise<string> {
  const { data } = await lastRecorded("owner.asked", sessionID, asked);
  const [form] = needList(await api("session.form.list", { params: { sessionID } }), "data");
  const formID = needText(form, "id");
  assert.deepEqual(data, { requestID: formID, type: "form" });
  const key = needText(needList(form, "fields")[0], "key");
  await api("session.form.reply", { params: { sessionID, formID }, body: { answer: { [key]: "one" } } });
  assert.deepEqual((await lastRecorded("owner.answered", sessionID, asked)).data, { requestID: formID, type: "form" });
  return formID;
}

async function promptIsRecorded(sessionID: string, prompt: string, runs: number, answer?: () => Promise<string>) {
  const { messageID, at } = await send(sessionID, prompt);
  assert.deepEqual((await lastRecorded("prompt.sent", sessionID, runs)).data, { messageID, automation: false });
  await recordedTimes("run.started", sessionID, runs);
  const requestID = await answer?.();
  const session = await finished(sessionID, at);
  const { outputTokens } = (await lastRecorded("response.finished", sessionID, runs)).data;
  assert.ok(outputTokens > 0, `outputTokens is ${outputTokens}`);
  assert.deepEqual((await lastRecorded("run.ended", sessionID, runs)).data, { outcome: "succeeded" });
  return { session, outputTokens, requestID };
}

async function events(): Promise<string> {
  const since = Date.now();
  await pluginWithStatus(three, "active");
  await liveInstances(3);

  const created = await createSession(one, "Sample session");
  const sessionID = needText(created, "id");
  assert.deepEqual((await lastRecorded("session.seen", sessionID, 1)).data, {
    directory: one,
    projectID: needText(created, "projectID"),
    title: "Sample session",
    createdAt: needNumber(created, "time", "created"),
  });
  await rename(sessionID, "Renamed session");
  assert.deepEqual((await lastRecorded("session.seen", sessionID, 2)).data, { title: "Renamed session" });

  const { session, outputTokens } = await promptIsRecorded(sessionID, "Say ok", 1);
  const idle = needNumber(session, "time", "idle");
  await api("session.view", { params: { sessionID }, body: { idle } });
  assert.deepEqual((await lastRecorded("result.viewed", sessionID, 1)).data, { finishedAt: idle });

  const permission = await promptIsRecorded(sessionID, "RUN_DATE", 2, () => answerPermission(sessionID, 1));
  const form = await promptIsRecorded(sessionID, "ASK_FORM", 3, () => answerForm(sessionID, 2));

  await api("session.move", { params: { sessionID }, body: { directory: two } });
  const { data: moved } = await lastRecorded("session.seen", sessionID, 3);
  assert.deepEqual(moved, { directory: two, projectID: needText(await getSession(sessionID), "projectID") });
  await api("session.remove", { params: { sessionID } });
  await recordedTimes("session.removed", sessionID, 1);

  await settle();
  for (const { at, kind } of stored().filter((line) => "sessionID" in line && line.sessionID === sessionID))
    assert.ok(at >= since && at <= Date.now(), `${kind} has the time ${at}`);
  assertNothingDropped(MAPPING_FAILURES, since);
  const requests = `requests ${permission.requestID} and ${form.requestID} asked and answered`;
  return `session.seen 3, viewed 1, removed 1, prompts 3, runs 3 succeeded, ${outputTokens} output tokens, ${requests}, no unexpectedEvent or callFailed`;
}

async function subagent(): Promise<string> {
  const since = Date.now();
  const parentID = needText(await createSession(one, "Parent session"), "id");
  const { at: promptedAt } = await send(parentID, "SPAWN_SUB");
  const seen = await until("session.seen that names the parent", () =>
    stored()
      .filter(isOfKind("session.seen"))
      .find(({ data }) => data.parentID === parentID),
  );
  const childID = seen.sessionID;
  await answerPermission(childID, 1);
  await recordedTimes("run.ended", childID, 1);
  await until("end of every run", async () => {
    if ((await isActive(parentID)) || (await isActive(childID))) return undefined;
    await sleep(2000);
    return !((await isActive(parentID)) || (await isActive(childID))) || undefined;
  });
  assert.deepEqual(recorded("owner.asked", parentID), [], "the parent asked for nothing");
  await settle();
  assertNothingDropped(MAPPING_FAILURES, since);

  const moments = (sessionID: string) =>
    stored()
      .filter((line) => "sessionID" in line && line.sessionID === sessionID)
      .filter(({ kind }) => kind.startsWith("run.") || kind.startsWith("owner."))
      .map(({ kind, at }) => `${kind} +${at - promptedAt}`)
      .join(", ");
  return `the subagent's session.seen names the parent and its owner.asked the subagent; ms after the prompt: parent ${moments(parentID)}; subagent ${moments(childID)}`;
}

async function duplicates(since: number, before: number): Promise<string> {
  const live = await liveInstances(3);
  const files = live.map(({ name, lines }) => {
    const compared = lines.filter(
      ({ observation: { id, at } }) => id.startsWith("evt_") && at >= since && at <= before,
    );
    assert.equal(new Set(compared.map(({ observation }) => observation.id)).size, compared.length, `twice in ${name}`);
    return { name, raws: compared.map(({ raw }) => raw).sort() };
  });
  const [first] = files;
  assert.ok(first !== undefined && first.raws.length > 0, "rows 2 and 3 left no line to compare");
  for (const { name, raws } of files) assert.deepEqual(raws, first.raws, `${name} differs from ${first.name}`);
  return `${first.raws.length} evt_ identifiers, each in the files of all ${files.length} instances, with equal lines`;
}

function setModes(folder: number, file: number): void {
  for (const name of readdirSync(folders.spool)) chmodSync(join(folders.spool, name), file);
  chmodSync(folders.spool, folder);
}

const awayFolder = `${folders.spool}.away`;
const filler = join(folders.spool, "filler");

const brokenFolders: readonly { name: string; reason: DropReason; breakIt: () => void; repair: () => void }[] = [
  {
    name: "missing",
    reason: "writeFailed",
    breakIt: () => renameSync(folders.spool, awayFolder),
    repair: () => renameSync(awayFolder, folders.spool),
  },
  {
    name: "read-only",
    reason: "writeFailed",
    breakIt: () => setModes(0o500, 0o400),
    repair: () => setModes(0o700, 0o600),
  },
  {
    name: "over 50 MB",
    reason: "sizeLimit",
    breakIt: () => {
      writeFileSync(filler, "");
      truncateSync(filler, 51 * 1024 * 1024);
    },
    repair: () => rmSync(filler),
  },
];

async function harmlessness(): Promise<string> {
  const expected = await promptResult("Say ok");
  assert.equal(field(expected, "outcome"), "succeeded");
  await settle();

  const counts: string[] = [];
  for (const { name, reason, breakIt, repair } of brokenFolders) {
    const before = (await liveInstances(3)).map((writer) => writer.name);
    const since = Date.now();
    breakIt();
    try {
      assert.deepEqual(await promptResult("Say ok"), expected, `the result with the folder ${name}`);
    } finally {
      repair();
    }
    assert.deepEqual(await promptResult("Say ok"), expected, `the result after the folder was ${name}`);
    await settle();
    const live = await liveInstances(3);
    assert.deepEqual(live.map((writer) => writer.name).sort(), [...before].sort(), "the instances stayed the same");
    const dropped = live.map((writer) => droppedBy(writer, reason, since));
    assert.ok(
      dropped.every((count) => count > 0 && count === dropped[0]),
      `${reason} with the folder ${name}: ${dropped.join(", ")}`,
    );
    counts.push(`folder ${name}: ${reason} ${dropped.join(", ")}`);
  }

  const hidden = join(sandbox, "install.json");
  renameSync(folders.installFile, hidden);
  let error: string;
  try {
    touchPlugin();
    [error = ""] = needText(await pluginWithStatus(one, "failed"), "state", "error").split("\n");
    assert.ok(error.includes(folders.installFile), `the error is: ${error}`);
    assert.deepEqual(await promptResult("Say ok"), expected, "the result without the install file");
  } finally {
    renameSync(hidden, folders.installFile);
  }
  touchPlugin();
  for (const location of folders.locations) await pluginWithStatus(location, "active");
  await liveInstances(3);
  return `same result each time; ${counts.join("; ")}; without the install file failed with "${error}", then active again`;
}

async function fork(): Promise<string> {
  const since = Date.now();
  const original = needText(await createSession(one, "Forked session"), "id");
  const { at } = await send(original, "Say ok");
  await finished(original, at);
  const answer = await api("session.fork", { params: { sessionID: original }, body: {} });
  const sessionID = needText(answer, "data", "id");
  const { id, data } = await lastRecorded("session.seen", sessionID, 1);
  assert.match(id, /^seen-evt_/);
  assert.equal(data.directory, one);
  assert.equal("parentID" in data, false, "the fork has a parent");
  await sleep(2000);
  await settle();
  assert.deepEqual(recorded("prompt.sent", sessionID), []);
  assertNothingDropped(MAPPING_FAILURES, since);
  return `session.seen ${id} with the folder and no parent, no prompt.sent for the fork`;
}

async function firstSight(): Promise<string> {
  const since = await restartServer();
  const session = await createSession(one);
  const sessionID = needText(session, "id");
  await sleep(2000);
  assert.deepEqual(writersOfThisServer(), [], "an instance was loaded before the prompt");

  const { at } = await send(sessionID, "Say ok");
  await finished(sessionID, at);
  await settle();
  // opencode names a session without a title during its first run, and that gives a session.seen of its own.
  const [seen, ...others] = recorded("session.seen", sessionID).filter(({ id }) => id.startsWith("seen-"));
  assert.ok(seen !== undefined && others.length === 0, `session.seen from a lookup: ${others.length + 1}`);
  const { id, data } = seen;
  const { directory, projectID, createdAt } = data;
  assert.deepEqual(
    { directory, projectID, createdAt },
    { directory: one, projectID: needText(session, "projectID"), createdAt: needNumber(session, "time", "created") },
  );
  assertNothingDropped(MAPPING_FAILURES, since);
  const trigger = stored().find((line) => `seen-${line.id}` === id);
  return `session.seen from the first ${trigger?.kind} with folder, project and creation time${"title" in data ? "" : ", no title"}, no unexpectedEvent or callFailed`;
}

const crowdNumbers = Array.from({ length: CROWD }, (_, index) => index + 1);
const crowdTitle = (number: number): string => `Crowd ${number}`;

async function tenAtATime<Item>(items: readonly Item[], work: (item: Item) => Promise<unknown>): Promise<void> {
  const waiting = [...items];
  const worker = async () => {
    for (let item = waiting.shift(); item !== undefined; item = waiting.shift()) await work(item);
  };
  await Promise.all(Array.from({ length: 10 }, worker));
}

async function longRunBehindTheFirstPage(sessionID: string, serverStartedAt: number, promptedAt: number) {
  const deadline = promptedAt + 60_000;
  while (true) {
    const page = needList(await api("session.list", { params: { limit: String(PAGE_SIZE) } }), "data");
    const position = page.findIndex((listed) => field(listed, "id") === sessionID);
    const session = await getSession(sessionID);
    const updatedAt = needNumber(session, "time", "updated");
    const missing = [
      ...(position >= 0 ? [`R is number ${position + 1} of ${page.length} on the first page`] : []),
      ...(isBusy(session) ? [] : ["R is not busy"]),
      ...(updatedAt < serverStartedAt
        ? [`R was updated ${serverStartedAt - updatedAt} ms before the server start`]
        : []),
    ];
    if (missing.length === 0) return;
    if (Date.now() >= deadline)
      throw new Error(
        `not set up: ${missing.join("; ")}; R has ${JSON.stringify(field(session, "time"))}, prompted at ${promptedAt}, last on page ${JSON.stringify(field(page.at(-1), "time"))}`,
      );
    await sleep(500);
  }
}

interface Lifetime {
  readonly openedAt: number;
  readonly closedAt: number;
}

const lifetime = (writer: Writer): Lifetime => ({
  openedAt: openedAt(writer),
  closedAt: isClosed(writer) ? (lastLine(writer)?.at ?? 0) : Date.now(),
});

function timeWith(matches: (instances: number) => boolean, lives: readonly Lifetime[], from: number, to: number) {
  const inside = lives.flatMap(({ openedAt, closedAt }) => [openedAt, closedAt]).filter((at) => at > from && at < to);
  const moments = [from, ...inside.sort((left, right) => left - right), to];
  return moments.slice(1).reduce((sum, end, index) => {
    const start = moments[index] ?? from;
    const instances = lives.filter(({ openedAt, closedAt }) => openedAt <= start && closedAt >= end).length;
    return matches(instances) ? sum + end - start : sum;
  }, 0);
}

async function reloadDuringRun(sessionID: string): Promise<string> {
  const serverStartedAt = await restartServer();
  for (const location of folders.locations) await pluginWithStatus(location, "active");
  await liveInstances(3);
  const crowd: string[] = [];
  await tenAtATime(crowdNumbers, async (number) => {
    crowd.push(needText(await createSession(three, crowdTitle(number)), "id"));
  });

  const { at: promptedAt } = await send(sessionID, "WAIT_120");
  await tenAtATime(crowd, (id) => rename(id, "Renamed crowd"));
  await longRunBehindTheFirstPage(sessionID, serverStartedAt, promptedAt);

  const reloadedAt = Date.now();
  const reload = api("location.reload").then(() => Date.now() - reloadedAt);
  await sleep(10_000);
  const touchedAt = Date.now();
  touchPlugin();
  const reloadTook = await reload;
  await finished(sessionID, promptedAt, 150_000);
  await sleep(SIGNS_OF_LIFE_MS);

  await recordedTimes("run.started", sessionID, 1);
  const { at: endedAt } = await lastRecorded("run.ended", sessionID, 1);
  assert.deepEqual(
    readWriters().flatMap((writer) => signsOfLife(writer, sessionID).filter(({ at }) => at > endedAt)),
    [],
    "signs of life after the end of the run",
  );
  const writers = writersOfThisServer();
  const finders = writers.filter(
    (writer) => openedAt(writer) > reloadedAt && signsOfLife(writer, sessionID).length > 0,
  );
  assert.ok(finders.length > 0, "no instance that started after the reload found the run");

  const locations = folders.locations.length;
  const replaced = writers.filter(isClosed);
  assert.equal(writers.length - replaced.length, locations, "instances without spool.closed as their last line");
  const originals = writers.filter((writer) => openedAt(writer) < reloadedAt);
  assert.ok(originals.every(isClosed), "an instance from before the reload is still open");
  for (const { name, lines } of writers)
    assert.ok(
      lines.slice(0, -1).every(({ observation }) => observation.kind !== "spool.closed"),
      `${name} wrote after spool.closed`,
    );
  await settle();
  assertNothingDropped(DROP_REASONS, serverStartedAt);

  const lives = writers.map(lifetime);
  const doubled = timeWith((instances) => instances > locations, lives, reloadedAt, endedAt);
  const lacking = timeWith((instances) => instances < locations, lives, reloadedAt, endedAt);
  const alone = timeWith((instances) => instances === 0, lives, reloadedAt, endedAt);
  return [
    `reload took ${seconds(reloadTook)}, plugin file touched after ${seconds(touchedAt - reloadedAt)}, run ended after ${seconds(endedAt - reloadedAt)}`,
    `run.started 1, run.ended 1, run.alive from ${finders.length} instances newer than the reload, none after the end`,
    `${replaced.length} replaced instances closed`,
    `two instances of one location for at least ${seconds(doubled)}, a location without one for at least ${seconds(lacking)}, no instance at all for ${seconds(alone)}`,
  ].join("; ");
}

async function restartDuringRun(sessionID: string): Promise<string> {
  await send(sessionID, "WAIT_40");
  await recordedTimes("run.started", sessionID, 2);
  await sleep(5000);
  const restartedAt = await restartServer();

  const session = await getSession(sessionID);
  assert.ok(isBusy(session), "not set up: R is not busy after the restart");
  assert.equal(await isActive(sessionID), false, "not set up: R is running after the restart");
  await pluginWithStatus(one, "active");
  for (const writer of await liveInstances(1)) assert.ok(openedAt(writer) > restartedAt);

  await sleep(SIGNS_OF_LIFE_MS);
  await settle();
  assert.deepEqual(
    recorded("run.alive", sessionID).filter(({ at }) => at > restartedAt),
    [],
    "signs of life after the restart",
  );
  assertNothingDropped(DROP_REASONS, restartedAt);
  const behind = restartedAt - needNumber(session, "time", "busy");
  return `after the restart R is marked busy since ${seconds(behind)} before it, nothing runs, and a new instance wrote no run.alive for it in ${seconds(SIGNS_OF_LIFE_MS)}`;
}

async function reloadAndRestart(): Promise<string> {
  const sessionID = needText(await createSession(one, "Long run"), "id");
  const reload = await reloadDuringRun(sessionID);
  return `${reload}; ${await restartDuringRun(sessionID)}`;
}

function linesToSave(): (line: Line) => boolean {
  const titles = new Set(crowdNumbers.slice(SAVED_CROWD).map(crowdTitle));
  const leftOut = new Set(
    stored()
      .filter(isOfKind("session.seen"))
      .flatMap(({ sessionID, data }) => (data.title !== undefined && titles.has(data.title) ? [sessionID] : [])),
  );
  return ({ observation }) => !("sessionID" in observation && leftOut.has(observation.sessionID));
}

function replaceFolder(target: string, files: readonly { readonly name: string; readonly content: string }[]): void {
  const temporary = mkdtempSync(`${target}.`);
  const fresh = join(temporary, "new");
  const former = join(temporary, "former");
  mkdirSync(fresh);
  for (const { name, content } of files) writeFileSync(join(fresh, name), content);

  if (existsSync(target)) renameSync(target, former);
  try {
    renameSync(fresh, target);
  } catch (error) {
    if (existsSync(former)) renameSync(former, target);
    throw error;
  }
  rmSync(temporary, { recursive: true });
}

async function saveFixtures(): Promise<string> {
  const { stdout } = await run("opencode", ["--version"]);
  const [version] = stdout.match(/\d+\.\d+\.\d+/) ?? [];
  if (version === undefined) throw new Error(`opencode gives no version: ${stdout}`);
  const isSaved = linesToSave();
  const files = readdirSync(folders.spool).map((name) => ({
    name,
    content: readLines(name)
      .filter(isSaved)
      .map(({ raw }) => `${raw.replaceAll(sandbox, "/sandbox")}\n`)
      .join(""),
  }));
  for (const { name, content } of files)
    assert.doesNotMatch(content, /"\/(?!sandbox\/)/, `a path of this machine in ${name}`);

  const target = fileURLToPath(new URL(`../../../fixtures/spool/sandbox-${version}`, import.meta.url));
  replaceFolder(target, files);
  return target;
}

interface Row {
  readonly title: string;
  readonly prove: () => Promise<string>;
}

interface Outcome {
  readonly passed: boolean;
  readonly detail: string;
}

let eventsFrom = 0;
let eventsTo = 0;

const rows: readonly Row[] = [
  { title: "Loading", prove: loading },
  {
    title: "Events",
    prove: () => {
      eventsFrom = Date.now();
      return events();
    },
  },
  {
    title: "A subagent",
    prove: () =>
      subagent().finally(() => {
        eventsTo = Date.now();
      }),
  },
  { title: "Duplicates", prove: () => duplicates(eventsFrom, eventsTo) },
  { title: "Harmlessness and counting", prove: harmlessness },
  { title: "A fork", prove: fork },
  { title: "First sight", prove: firstSight },
  { title: "Reload and restart during a run", prove: reloadAndRestart },
];

async function outcomeOf({ prove }: Row): Promise<Outcome> {
  try {
    return { passed: true, detail: await prove() };
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    return { passed: false, detail: message.replace(/\s+/g, " ") };
  }
}

const options = process.argv.slice(2);
if (options.some((option) => option !== SAVE_OPTION)) {
  console.error(`usage: proof-plugin.ts [${SAVE_OPTION}]`);
  process.exit(2);
}

let failed = 0;
let loaded = true;
for (const [index, row] of rows.entries()) {
  const outcome: Outcome = loaded
    ? await outcomeOf(row)
    : { passed: false, detail: "not run, because the plugin did not load" };
  if (index === 0) loaded = outcome.passed;
  if (!outcome.passed) failed += 1;
  console.log(`row ${index + 1} ${outcome.passed ? "pass" : "FAIL"}  ${row.title}: ${outcome.detail}`);
}
if (failed === 0 && options.includes(SAVE_OPTION)) console.log(`spool lines saved in ${await saveFixtures()}`);
process.exitCode = failed === 0 ? 0 : 1;
