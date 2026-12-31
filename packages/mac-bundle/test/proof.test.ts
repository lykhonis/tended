import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { type ProofOutcome, prove } from "../src/proof.ts";
import { type Fakes, fakes } from "./support/fakes.ts";

const buildTime = "2026-01-05T10:00:00.000Z";
const output = "/app/.build/proof";
const errors = `${output}/errors.txt`;
const hash = "A".repeat(40);
const signed: Fakes = { identity: "Sample Signing", keychain: `  1) ${hash} "Sample Signing"\n` };

interface Table {
  readonly build?: string;
  readonly count?: number;
  readonly seen?: string;
}
const table = (result: string, { build = buildTime, count = 2, seen = "Nothing" }: Table = {}): string =>
  [
    `# Proof\n\nBuild: ${build}\nSigned: Sample Signing\nRows: ${count}\n`,
    "| # | Assumption | Result | Seen |",
    "| --- | --- | --- | --- |",
    "| 1 | Always | skipped | Nothing |",
    `| 2 | One \\| two | ${result} | ${seen} |\n`,
  ].join("\n");

const run = (given: Fakes, args: readonly string[] = []): ProofOutcome =>
  prove("SampleProof", args, buildTime, "/app", fakes(given).dependencies, () => {});

test("makes a debug bundle of its own without the plugin, signs it, and starts it as macOS starts an app", () => {
  const { steps, dependencies } = fakes(signed);
  prove("SampleProof", ["--rows", "1"], buildTime, "/app", dependencies, (message) => steps.push(`tell ${message}`));
  const bundle = "/app/.build/bundle/Sample Proof.app";
  assert.deepEqual(steps, [
    "security find-identity -v -p codesigning",
    "swift package dump-package",
    "swift build --configuration debug --product SampleProof",
    "swift build --configuration debug --product SampleProof --show-bin-path",
    `remove ${bundle}`,
    `create ${bundle}/Contents/MacOS`,
    `copy /built/SampleProof ${bundle}/Contents/MacOS/SampleProof`,
    `write ${bundle}/Contents/Info.plist Sample Proof|dev.example.sample-proof|SampleProof|27.0|AppIcon`,
    `plutil -lint -s ${bundle}/Contents/Info.plist`,
    `create ${bundle}/Contents/Resources`,
    `xcrun actool /app/Assets/AppIcon.icon /app/Assets/Symbols.xcassets --compile ${bundle}/Contents/Resources --app-icon AppIcon --platform macosx --minimum-deployment-target 27.0 --output-partial-info-plist /app/.build/bundle/Sample Proof.assets.plist --output-format human-readable-text --errors --warnings`,
    "plutil -extract CFBundleIconName raw -o - /app/.build/bundle/Sample Proof.assets.plist",
    `write ${bundle}/Contents/Resources/build.txt ${buildTime}\n`,
    `codesign --force --sign ${hash} --options runtime ${bundle}`,
    `create ${output}`,
    `remove ${errors}`,
    "tell To stop the proof, run this in another terminal window: pkill -INT -x SampleProof. Ctrl-C does not stop it.",
    `open -n -W --stderr ${errors} ${bundle} --args --output ${output} --results ${output}/results.md --build ${buildTime} --identifier dev.example.sample-proof --signed-by Sample Signing --certificate ${hash} --rows 1`,
  ]);
});

for (const [name, given, args, file] of [
  ["signed with an identity", signed, [], `${output}/results.md`],
  ["signed ad hoc", {}, [], `${output}/results-adhoc.md`],
  ["a dry run signed with an identity", signed, ["--rows", "1", "--dry"], `${output}/results-dry.md`],
  ["a dry run signed ad hoc", {}, ["--dry"], `${output}/results-dry.md`],
] satisfies [string, Fakes, string[], string][]) {
  test(`${name}, it names its own results to the app and removes no other`, () => {
    const { steps, dependencies } = fakes(given);
    prove("SampleProof", args, buildTime, "/app", dependencies, () => {});
    const start = steps.at(-1);
    assert.ok(start?.includes(` --results ${file} `));
    assert.equal(start?.includes("--signed-by"), "identity" in given);
    assert.equal(start?.includes("--certificate"), "identity" in given);
    assert.deepEqual(
      steps.filter((step) => step.startsWith(`remove ${output}`)),
      [`remove ${errors}`],
    );
  });

  test(`${name}, it passes by its own results without a failed row`, () => {
    for (const text of [table("passed"), table("skipped"), table("skipped", { seen: "a \\| failed \\| row failed" })])
      assert.deepEqual(run({ ...given, leftByApp: { [file]: text } }, args), { kind: "results", text, passed: true });
    const text = table("failed");
    assert.deepEqual(run({ ...given, leftByApp: { [file]: text } }, args), { kind: "results", text, passed: false });
  });
}

test("results of another run, cut or empty ones are none", () => {
  const file = `${output}/results.md`;
  const whole = table("passed");
  const none = { kind: "none", file, errors: undefined };
  assert.deepEqual(run(signed), none);
  for (const text of [
    "",
    "\n",
    "something else",
    table("passed", { build: "2026-01-04T10:00:00.000Z" }),
    table("passed", { build: `${buildTime}0` }),
    table("passed", { count: 3 }),
    table("passed", { count: 0 }),
    table("unknown"),
    whole.slice(0, -3),
    whole.slice(0, whole.indexOf("| 2 |")),
    whole.slice(0, whole.indexOf("| # |")),
  ])
    assert.deepEqual(run({ ...signed, leftByApp: { [file]: text } }), none, text);
  assert.deepEqual(run({ ...signed, leftByApp: { [`${output}/results-adhoc.md`]: whole } }), none);
});

test("without results it gives what the app wrote as errors in this run", () => {
  const file = `${output}/results.md`;
  assert.deepEqual(run({ ...signed, leftByApp: { [errors]: "Usage\n" } }), { kind: "none", file, errors: "Usage\n" });
  assert.deepEqual(run({ ...signed, present: { [errors]: "Old\n" } }), { kind: "none", file, errors: undefined });
});

test("a start that fails is an error that holds what the app wrote", () => {
  assert.throws(
    () => run({ ...signed, failing: "open", leftByApp: { [errors]: "Crashed\n" } }),
    /open failed\nCrashed/,
  );
  assert.throws(() => run({ ...signed, failing: "open" }), /^Error: open failed$/);
});

test("without an executable it prints the usage", () => {
  const proof = fileURLToPath(new URL("../src/proof.ts", import.meta.url));
  for (const args of [[], ["--dry"]]) {
    const outcome = spawnSync(process.execPath, [proof, ...args], { encoding: "utf8" });
    assert.equal(outcome.status, 2);
    assert.match(outcome.stderr, /usage: proof\.ts <executable> \[arguments\]/);
  }
});
