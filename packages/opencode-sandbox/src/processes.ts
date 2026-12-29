import { execFile } from "node:child_process";
import { setTimeout as sleep } from "node:timers/promises";

const stopMilliseconds = 5000;
const pollMilliseconds = 100;

async function listProcesses(...columns: readonly string[]): Promise<readonly string[]> {
  // In another character set ps rewrites the letters of a path that are not ASCII.
  const env = { ...process.env, LC_ALL: "en_US.UTF-8" };
  return new Promise((resolve, reject) => {
    execFile("ps", ["-x", "-ww", ...columns], { env, maxBuffer: Number.POSITIVE_INFINITY }, (error, stdout) =>
      error === null ? resolve(stdout.split("\n")) : reject(error),
    );
  });
}

// The processes that belong to the sandbox: those whose environment names its folder, and the trusted and the named
// ones with everything below them. Both are needed: a detached process is found only by its environment, and macOS
// hides the environment of its own programs, such as /bin/sleep. A named one counts only when its environment names the
// folder too, because the system may have given the number in a file to another process.
async function sandboxProcesses(
  folder: string,
  trusted: ReadonlySet<number>,
  named: ReadonlySet<number>,
): Promise<ReadonlySet<number>> {
  const [plain, withEnvironment] = await Promise.all([
    listProcesses("-o", "pid=", "-o", "command="),
    listProcesses("-E", "-o", "pid=", "-o", "ppid=", "-o", "command="),
  ]);

  const commands = new Map<number, string>();
  for (const line of plain) {
    const [, pid, command] = line.match(/^ *(\d+) (.*)$/) ?? [];
    if (pid !== undefined && command !== undefined) commands.set(Number(pid), command);
  }

  const parents = new Map<number, number>();
  const found = new Set<number>();
  for (const line of withEnvironment) {
    const [, id, parent, text] = line.match(/^ *(\d+) +(\d+) (.*)$/) ?? [];
    if (id === undefined || text === undefined) continue;
    const pid = Number(id);
    parents.set(pid, Number(parent));
    const command = commands.get(pid);
    if (command === undefined || !text.startsWith(command)) continue;
    if (`${text.slice(command.length)} `.includes(` TRACKER_SANDBOX=${folder} `)) found.add(pid);
  }

  const roots = new Set([...trusted, ...[...named].filter((pid) => found.has(pid))]);
  for (const pid of parents.keys()) {
    let above: number | undefined = pid;
    while (above !== undefined && parents.has(above) && !roots.has(above)) above = parents.get(above);
    if (above !== undefined && parents.has(above)) found.add(pid);
  }
  return found;
}

export interface SandboxRoots {
  /** Processes the program started itself and that still run. */
  readonly started: ReadonlySet<number>;
  /** Processes that files of the sandbox name. */
  readonly named: ReadonlySet<number>;
}

export async function stopProcesses(folder: string, { started, named }: SandboxRoots): Promise<ReadonlySet<number>> {
  const killAt = performance.now() + stopMilliseconds;
  const terminated = new Set<number>();
  let remaining = await sandboxProcesses(folder, started, named);
  while (remaining.size > 0 && performance.now() < killAt + stopMilliseconds) {
    for (const pid of remaining) {
      if (performance.now() >= killAt) signal(pid, "SIGKILL");
      else if (!terminated.has(pid)) signal(pid, "SIGTERM");
      terminated.add(pid);
    }
    await sleep(pollMilliseconds);
    remaining = await sandboxProcesses(folder, remaining, named);
  }
  return remaining;
}

function signal(pid: number, name: "SIGTERM" | "SIGKILL"): void {
  try {
    process.kill(pid, name);
  } catch {
    // It ended in the meantime, or it may not be signalled, and then it is named as left at the end.
  }
}
