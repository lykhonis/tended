export type Route =
  { readonly kind: "run"; readonly args: readonly string[] } | { readonly kind: "refuse"; readonly reason: string };

const oneWordCommands = new Set(["api", "mini", "models", "reload", "run", "stats"]);

const twoWordCommands = new Set([
  "auth export",
  "auth import",
  "auth list",
  "auth login",
  "auth logout",
  "auth switch",
  "debug agents",
  "debug config",
  "debug heap-dump",
  "machine add",
  "machine list",
  "machine remove",
  "machine update",
  "mcp auth",
  "mcp list",
  "mcp logout",
  "plugin check",
  "plugin list",
  "plugin update",
  "session delete",
  "session export",
  "session import",
  "session list",
]);

const printsAndEnds = new Set(["--version", "-v", "--help", "-h"]);
const interfaceOptionsWithValue = new Set(["--log-level", "--prompt", "-p", "--server", "--session", "-s"]);
const interfaceOptions = new Set(["--auto", "--continue", "-c", "--print-logs", "--standalone"]);

const run = (args: readonly string[]): Route => ({ kind: "run", args });
const refuse = (reason: string): Route => ({ kind: "refuse", reason });

export function sharedServerRefusal(args: readonly string[]): string | undefined {
  if (args[0] === "service") return "'opencode service' is refused, because it manages the shared background server";
  if (args[0] === "serve" && args.some((argument) => argument.startsWith("--service")))
    return "'opencode serve --service' is refused, because it runs as the shared background server";
  return undefined;
}

export function route(args: readonly string[], serverUrl: string | undefined): Route {
  if (usesNoServer(args)) return run(args);

  const words = commandWords(args);
  if (words !== undefined) {
    const named = namedServer(args);
    if (named === "without a URL") return refuse("--server needs a URL");
    if (named === "yes") return run(args);
  }

  const command = `'${["opencode", ...args].join(" ")}'`;
  if (serverUrl === undefined) return refuse(`${command} needs a server; run opencode-sandbox with --serve`);
  if (words === undefined)
    return refuse(
      `${command} is refused, because it is not known to accept --server; flags go after the command's name`,
    );
  return run([...args.slice(0, words), "--server", serverUrl, ...args.slice(words)]);
}

function usesNoServer(args: readonly string[]): boolean {
  const [first = "", second = ""] = args;
  if (first === "serve" || (first === "debug" && second === "paths")) return true;
  return args.length === 1 && printsAndEnds.has(first);
}

// How many words name the command; opencode 2.6.7 accepts --server right after them.
function commandWords(args: readonly string[]): number | undefined {
  const [first = "", second = ""] = args;
  if (oneWordCommands.has(first)) return 1;
  if (twoWordCommands.has(`${first} ${second}`)) return 2;
  return opensInterface(args) ? 0 : undefined;
}

function opensInterface(args: readonly string[]): boolean {
  let folders = 0;
  for (let index = 0; index < args.length; index++) {
    const argument = args[index] ?? "";
    if (interfaceOptionsWithValue.has(argument)) {
      index++;
      if (index === args.length) return false;
      continue;
    }
    if (interfaceOptions.has(argument) || /^--.*=/s.test(argument)) continue;
    const isFolder = argument === "." || argument === ".." || argument.includes("/");
    if (argument.startsWith("-") || !isFolder) return false;
    folders++;
  }
  return folders <= 1;
}

function namedServer(args: readonly string[]): "yes" | "no" | "without a URL" {
  for (const [index, argument] of args.entries()) {
    if (argument === "--") return "no";
    if (argument === "--server=" || (argument === "--server" && !args[index + 1])) return "without a URL";
    if (argument === "--server" || argument === "--standalone" || argument.startsWith("--server=")) return "yes";
  }
  return "no";
}
