import { execFile } from "node:child_process";
import { join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { parseArgs, promisify, stripVTControlCharacters } from "node:util";
import { readServerFile } from "../../../opencode-sandbox/src/server-file.ts";
import { printed, reportRows, SESSIONS } from "./live-report.ts";
import { sandboxFolder } from "./model-setup.ts";
import { createSession, pluginWithStatus } from "./opencode.ts";
import { proofFolders } from "./proof-setup.ts";
import { isClosed, readWriters } from "./spool-lines.ts";

const USAGE = "usage: proof-live.ts [--report=<spool folder>] [--rows=<letters a to g>]";
const ALL_ROWS = "abcdefg";
const ROW_BEHIND = "g";
/** Counted from the return key, so that a person can click away before opencode starts. */
const SECONDS_TO_CLICK_AWAY = 20;

interface Options {
  readonly report: string | undefined;
  readonly rows: string;
}

interface Step {
  readonly title: string;
  readonly actions: readonly string[];
}

function readOptions(): Options | undefined {
  try {
    const { report, rows = ALL_ROWS } = parseArgs({
      options: { report: { type: "string" }, rows: { type: "string" } },
    }).values;
    return report === "" || !/^[a-g]+$/.test(rows) ? undefined : { report, rows };
  } catch {
    return undefined;
  }
}

const openAlpha: Step = {
  title: "window 1",
  actions: [
    "Open a new terminal window. This is window 1.",
    'Paste command A and press return. Wait until you see "Ask anything".',
    "Press ctrl+x l. A list of sessions opens.",
    "Type ALPHA and press return.",
    "Type ok and press return.",
  ],
};

const startBehind = (window: string): Step => ({
  title: window,
  actions: [
    `Open a new terminal window. This is ${window}. Place it so that you still see window 1.`,
    "Paste command B. Do not press return yet. Read the next two lines first.",
    `Press return. For ${SECONDS_TO_CLICK_AWAY} seconds nothing appears in ${window}.`,
    `At once, while ${window} is still empty: click window 1.
      The click must come before opencode appears in ${window}. If opencode was first: click ${window},
      type /exit, press return, and start again at "Paste command B".`,
    `Touch nothing until opencode appears in ${window}. Then count slowly to 20, and still touch nothing.`,
    `Click ${window}.`,
    "Click window 1.",
  ],
});

const quit = (window: string): string => `Click ${window}, type /exit and press return.`;
const finish = "Click this window and press return. The result appears here.";

const everyStep: readonly Step[] = [
  openAlpha,
  {
    title: "window 1",
    actions: [
      "Press ctrl+x l.",
      "Type BETA and press return. BETA opens in a second tab.",
      "Type WAIT_30 and press return. The answer takes 30 seconds. Do not wait for it.",
    ],
  },
  {
    title: "window 1",
    actions: ["At once: click the tab ALPHA at the top.", "Type ok and press return."],
  },
  {
    title: "window 2",
    actions: [
      "Open a new terminal window. This is window 2.",
      'Paste command A and press return. Wait until you see "Ask anything".',
      "Press ctrl+x l.",
      "Type GAMMA and press return.",
      "Type ok and press return.",
    ],
  },
  { title: "window 1", actions: ["Click window 1. It shows ALPHA.", "Type ok and press return."] },
  startBehind("window 3"),
  {
    title: "another app",
    actions: [
      "Click a window of another app, such as Finder. Not a terminal window.",
      "Count slowly to 10.",
      "Click window 1.",
    ],
  },
  {
    title: "the end",
    actions: [
      "In window 1, click the tab BETA at the top.",
      "In window 1, type /exit and press return.",
      quit("window 2"),
      quit("window 3"),
      finish,
    ],
  },
];

const stepsBehind: readonly Step[] = [
  openAlpha,
  startBehind("window 2"),
  { title: "the end", actions: [quit("window 1"), quit("window 2"), finish] },
];

function numbered(steps: readonly Step[]): string {
  let line = 0;
  return steps
    .map(({ title, actions }, index) => {
      const lines = actions.map((action) => {
        line += 1;
        return `  ${String(line).padStart(2)}. ${action}`;
      });
      return [`Step ${index + 1}, ${title}`, ...lines].join("\n");
    })
    .join("\n\n");
}

function checklist(rows: string, command: string): string {
  const [steps, minutes, windows] =
    rows === ROW_BEHIND ? ([stepsBehind, 2, "two"] as const) : ([everyStep, 10, "three"] as const);
  return `
PROOF SESSION, about ${minutes} minutes

Good to know
  - This runs in a separate opencode. Your own opencode and its sessions are not touched.
  - Work in the terminal app you use every day. You open ${windows} new terminal windows on the way.
    Each is a window of its own, not a tab and not a split pane.
  - Place the windows so that you can see a part of each one, and this list.
  - "Click window 1" means: click its title bar once.
  - "ctrl+x l" means: hold ctrl, press x, let go of both, then press l.
  - A typing mistake is no problem: correct it, or send the right text after it. Extra clicks and pauses
    are no problem either, except where a line says "at once".
  - opencode may show a notice about an update. Leave it.
  - When opencode ends, it prints a line "Continue  opencode -s ...". Do not run that line.

COMMAND A
${command}

COMMAND B
sleep ${SECONDS_TO_CLICK_AWAY}; ${command}

${numbered(steps)}
`;
}

const windowsStillOpen = (spool: string): number =>
  readWriters(spool).filter((writer) => writer.part === "tui" && !isClosed(writer)).length;

async function waitForReturn(spool: string): Promise<void> {
  let wasTold = false;
  for await (const line of createInterface({ input: process.stdin })) {
    if (line.trim() !== "") {
      console.log("This window waits for the return key only. Type that text in the window the list names.");
      continue;
    }
    const open = windowsStillOpen(spool);
    if (open === 0 || wasTold) return;
    wasTold = true;
    console.log(`opencode still runs in ${open} of your windows. Type /exit there, then press return here again.`);
    console.log("If you see none, press return again.");
  }
}

async function holdSession(rows: string): Promise<string> {
  const sandbox = sandboxFolder();
  const { plugin, spool, locations } = proofFolders(sandbox);
  const [location] = locations;
  const file = readServerFile(sandbox);
  if (file.kind !== "server") throw new Error("the sandbox names no server");

  const { stdout: version } = await promisify(execFile)("opencode", ["--version"]);
  await pluginWithStatus(plugin, location, "active");
  for (const title of SESSIONS) await createSession(location, title);

  console.log(checklist(rows, `${join(sandbox, "bin", "opencode")} --server ${file.server.url} ${location}`));
  await waitForReturn(spool);
  // An open terminal on the input would keep this program running.
  process.stdin.destroy();
  console.log(`Recorded with ${stripVTControlCharacters(version).trim()}`);
  return spool;
}

function report(spool: string, asked: string): boolean {
  const rows = reportRows(readWriters(spool)).filter(({ letter }) => asked.includes(letter));
  const failed = rows.filter(({ outcome }) => !outcome.passed).map(({ letter }) => letter);
  console.log(`\nRESULT\n\n${rows.map(printed).join("\n")}\n`);
  console.log(failed.length === 0 ? "Every row passed." : `Failed: ${failed.join(", ")}.`);
  return failed.length === 0;
}

const options = readOptions();
if (options === undefined) {
  console.error(USAGE);
  process.exit(2);
}

const { rows } = options;
const spool = options.report === undefined ? await holdSession(rows) : resolve(options.report);
process.exitCode = report(spool, rows) ? 0 : 1;
if (options.report === undefined)
  console.log(
    `\nThe recording is kept. To see this result again:\npnpm nx run opencode-plugin:proof-live-report --output-style=static --report=${spool} --rows=${rows}\n`,
  );
