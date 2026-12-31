import { join } from "node:path";
import { assemble, type Dependencies, readRequired } from "./bundle.ts";
import { fail, messageOf } from "./failure.ts";
import { type Certificate, productName } from "./parts.ts";
import { appFolder, systemDependencies } from "./system.ts";

export type ProofOutcome =
  | { readonly kind: "results"; readonly text: string; readonly passed: boolean }
  | { readonly kind: "none"; readonly file: string; readonly errors: string | undefined };

const cell = String.raw`(?:\\.|[^|\\])*`;
const resultRow = new RegExp(String.raw`^\| \d+ \|${cell}\| (?<result>passed|failed|skipped) \|${cell}\|$`);

function resultsName(args: readonly string[], certificate: Certificate | undefined): string {
  if (args.includes("--dry")) return "results-dry.md";
  return certificate === undefined ? "results-adhoc.md" : "results.md";
}

function readResults(text: string, buildTime: string): { readonly passed: boolean } | undefined {
  const lines = text.split("\n");
  const rows = lines.flatMap((line) => resultRow.exec(line)?.groups?.result ?? []);
  const isWhole = rows.length > 0 && lines.includes(`Rows: ${rows.length}`);
  if (!isWhole || !lines.includes(`Build: ${buildTime}`)) return undefined;
  return { passed: !rows.includes("failed") };
}

export function prove(
  executable: string,
  args: readonly string[],
  buildTime: string,
  appFolder: string,
  dependencies: Dependencies,
  tell: (message: string) => void,
): ProofOutcome {
  const { run, files } = dependencies;
  const name = `${productName(readRequired(files, appFolder, "product.env"))} Proof`;
  const parts = {
    name,
    executable,
    plugin: false,
    hardenedRuntime: true,
    resources: { "build.txt": `${buildTime}\n` },
  };
  const { path, identifier, certificate } = assemble(parts, "debug", appFolder, dependencies);

  const output = join(appFolder, ".build", "proof");
  const file = join(output, resultsName(args, certificate));
  const errorsFile = join(output, "errors.txt");
  files.createFolder(output);
  files.remove(errorsFile);
  const signature =
    certificate === undefined ? [] : ["--signed-by", certificate.name, "--certificate", certificate.hash];
  const options = ["--output", output, "--results", file, "--build", buildTime, "--identifier", identifier];
  tell(`To stop the proof, run this in another terminal window: pkill -INT -x ${executable}. Ctrl-C does not stop it.`);
  try {
    // Started by LaunchServices, the app itself is asked for permissions, and not the terminal.
    run("open", ["-n", "-W", "--stderr", errorsFile, path, "--args", ...options, ...signature, ...args]);
  } catch (error) {
    const errors = files.read(errorsFile);
    throw new Error([messageOf(error), errors].filter(Boolean).join("\n"), { cause: error });
  }

  const text = files.read(file);
  const results = text === undefined ? undefined : readResults(text, buildTime);
  if (text === undefined || results === undefined) return { kind: "none", file, errors: files.read(errorsFile) };
  return { kind: "results", text, passed: results.passed };
}

if (import.meta.main) {
  const [executable, ...args] = process.argv.slice(2);
  if (executable === undefined || executable.startsWith("-")) fail("usage: proof.ts <executable> [arguments]", 2);
  try {
    const outcome = prove(executable, args, new Date().toISOString(), appFolder, systemDependencies(), console.log);
    if (outcome.kind === "none")
      fail([`this run wrote no whole results to ${outcome.file}`, outcome.errors].filter(Boolean).join("\n"), 1);
    console.log(outcome.text);
    process.exit(outcome.passed ? 0 : 1);
  } catch (error) {
    fail(messageOf(error), 1);
  }
}
