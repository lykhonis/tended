import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { createBundle, type Dependencies } from "../src/bundle.ts";

const template = "@BUNDLE_NAME@|@BUNDLE_ID@|@EXECUTABLE@|@MINIMUM_SYSTEM_VERSION@";
const description = JSON.stringify({
  platforms: [{ platformName: "macos", version: "27.0" }],
  products: [{ name: "SampleMain", targets: ["SampleMain"], type: { executable: null } }],
});

function fakes(prefix: string | undefined, local?: string): { steps: string[]; dependencies: Dependencies } {
  const steps: string[] = [];
  const contents = new Map([
    ["/app/product.env", "PRODUCT_NAME=Sample\n"],
    ["/app/Info.plist.template", template],
  ]);
  if (local !== undefined) contents.set("/app/local.env", local);
  return {
    steps,
    dependencies: {
      prefix,
      run: (command, args) => steps.push([command, ...args].join(" ")),
      capture: (command, args) => {
        steps.push([command, ...args].join(" "));
        return args.includes("dump-package") ? description : "/built\n";
      },
      files: {
        read: (path) => contents.get(path),
        write: (path, text) => steps.push(`write ${path} ${text}`),
        copy: (from, to) => steps.push(`copy ${from} ${to}`),
        createFolder: (path) => steps.push(`create ${path}`),
        remove: (path) => steps.push(`remove ${path}`),
      },
      copyPlugin: (destination) => steps.push(`copy plugin ${destination}`),
    },
  };
}

test("builds, assembles from nothing, checks and signs, in this order", () => {
  const { steps, dependencies } = fakes("dev.example");
  const bundle = "/app/.build/bundle/Sample Dev.app";
  assert.equal(createBundle("debug", "/app", dependencies), bundle);
  assert.deepEqual(steps, [
    "swift package dump-package",
    "swift build --configuration debug --product SampleMain",
    "swift build --configuration debug --product SampleMain --show-bin-path",
    `remove ${bundle}`,
    `create ${bundle}/Contents/MacOS`,
    `copy /built/SampleMain ${bundle}/Contents/MacOS/SampleMain`,
    `write ${bundle}/Contents/Info.plist Sample Dev|dev.example.sample-dev|SampleMain|27.0`,
    `plutil -lint -s ${bundle}/Contents/Info.plist`,
    `copy plugin ${bundle}/Contents/Resources/plugin`,
    `codesign --force --sign - ${bundle}`,
  ]);
});

test("takes the prefix from local.env when the variable is not set", () => {
  const { steps, dependencies } = fakes(undefined, "BUNDLE_ID_PREFIX=dev.file\n");
  assert.equal(createBundle("release", "/app", dependencies), "/app/.build/bundle/Sample.app");
  assert.ok(steps.some((step) => step.includes("|dev.file.sample|")));
});

test("fails before anything is built when there is no prefix", () => {
  const { steps, dependencies } = fakes(undefined);
  assert.throws(() => createBundle("release", "/app", dependencies), /BUNDLE_ID_PREFIX/);
  assert.deepEqual(steps, []);
});

test("an argument other than debug or release prints the usage", () => {
  const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));
  for (const args of [[], ["fast"]]) {
    const outcome = spawnSync(process.execPath, [main, ...args], { encoding: "utf8" });
    assert.equal(outcome.status, 2);
    assert.match(outcome.stderr, /usage: .*debug\|release/);
  }
});
