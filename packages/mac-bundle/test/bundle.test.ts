import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { createBundle } from "../src/bundle.ts";
import { fakes } from "./support/fakes.ts";

test("builds, assembles from nothing, checks and signs, in this order", () => {
  const { steps, dependencies } = fakes();
  const bundle = "/app/.build/bundle/Sample Dev.app";
  assert.equal(createBundle("debug", "/app", dependencies), bundle);
  assert.deepEqual(steps, [
    "swift package dump-package",
    "swift build --configuration debug --product SampleMain",
    "swift build --configuration debug --product SampleMain --show-bin-path",
    `remove ${bundle}`,
    `create ${bundle}/Contents/MacOS`,
    `copy /built/SampleMain ${bundle}/Contents/MacOS/SampleMain`,
    `write ${bundle}/Contents/Info.plist Sample Dev|dev.example.sample-dev|SampleMain|27.0|AppIcon`,
    `plutil -lint -s ${bundle}/Contents/Info.plist`,
    `copy plugin ${bundle}/Contents/Resources/plugin`,
    `create ${bundle}/Contents/Resources`,
    `xcrun actool /app/Assets/AppIcon.icon /app/Assets/Symbols.xcassets --compile ${bundle}/Contents/Resources --app-icon AppIcon --platform macosx --minimum-deployment-target 27.0 --output-partial-info-plist /app/.build/bundle/Sample Dev.assets.plist --output-format human-readable-text --errors --warnings`,
    "plutil -extract CFBundleIconName raw -o - /app/.build/bundle/Sample Dev.assets.plist",
    `codesign --force --sign - ${bundle}`,
  ]);
});

test("does not sign a bundle whose icon was not compiled", () => {
  const { steps, dependencies } = fakes({ iconAnswer: "\n" });
  assert.throws(() => createBundle("debug", "/app", dependencies), /no icon named AppIcon/);
  assert.ok(!steps.some((step) => step.startsWith("codesign")));
});

test("takes the prefix from local.env when the variable is not set", () => {
  const { steps, dependencies } = fakes({ prefix: undefined, local: "BUNDLE_ID_PREFIX=dev.file\n" });
  assert.equal(createBundle("release", "/app", dependencies), "/app/.build/bundle/Sample.app");
  assert.ok(steps.some((step) => step.includes("|dev.file.sample|")));
});

test("fails before anything is built when there is no prefix", () => {
  const { steps, dependencies } = fakes({ prefix: undefined });
  assert.throws(() => createBundle("release", "/app", dependencies), /BUNDLE_ID_PREFIX/);
  assert.deepEqual(steps, []);
});

const keychain = [
  `  1) ${"A".repeat(40)} "Sample Signing"`,
  `  2) ${"B".repeat(40)} "Sample Signing Two"`,
  `  3) ${"C".repeat(40)} "Twice"`,
  `  4) ${"D".repeat(40)} "Twice"`,
  `  5) ${"E".repeat(40)} "In two keychains"`,
  `  6) ${"E".repeat(40)} "In two keychains"`,
  "     6 valid identities found\n",
].join("\n");

const findIdentity = "security find-identity -v -p codesigning";

test("with an identity it looks into the keychain first and signs with the certificate of that name, and changes no other step", () => {
  const plain = fakes();
  const bundle = createBundle("release", "/app", plain.dependencies);
  assert.equal(plain.steps.at(-1), `codesign --force --sign - --options runtime ${bundle}`);
  for (const [identity, letter] of [
    ["Sample Signing", "A"],
    ["In two keychains", "E"],
  ] as const) {
    const { steps, dependencies } = fakes({ identity, keychain });
    assert.equal(createBundle("release", "/app", dependencies), bundle);
    assert.deepEqual(steps, [
      findIdentity,
      ...plain.steps.slice(0, -1),
      `codesign --force --sign ${letter.repeat(40)} --options runtime ${bundle}`,
    ]);
  }
});

test("the release bundle is signed with the hardened runtime, ad hoc or with the certificate", () => {
  const bundle = "/app/.build/bundle/Sample.app";
  const adHoc = fakes();
  assert.equal(createBundle("release", "/app", adHoc.dependencies), bundle);
  assert.equal(adHoc.steps.at(-1), `codesign --force --sign - --options runtime ${bundle}`);
  const signed = fakes({ identity: "Sample Signing", keychain });
  createBundle("release", "/app", signed.dependencies);
  assert.equal(signed.steps.at(-1), `codesign --force --sign ${"A".repeat(40)} --options runtime ${bundle}`);
});

test("the debug bundle is signed as before, without the hardened runtime, ad hoc or with the certificate", () => {
  const bundle = "/app/.build/bundle/Sample Dev.app";
  const adHoc = fakes();
  createBundle("debug", "/app", adHoc.dependencies);
  assert.equal(adHoc.steps.at(-1), `codesign --force --sign - ${bundle}`);
  const signed = fakes({ identity: "Sample Signing", keychain });
  createBundle("debug", "/app", signed.dependencies);
  assert.equal(signed.steps.at(-1), `codesign --force --sign ${"A".repeat(40)} ${bundle}`);
});

const appleEventsTemplate =
  "<key>NSAppleEventsUsageDescription</key>@BUNDLE_NAME@|@BUNDLE_ID@|@EXECUTABLE@|@MINIMUM_SYSTEM_VERSION@|@ICON_NAME@";
const appleEventsPresent = { "/app/Info.plist.template": appleEventsTemplate };
const entitlementsFile = "/app/.build/bundle/Sample.entitlements";

test("a hardened bundle whose template sends Apple Events writes its entitlements file before it is signed with them", () => {
  const { steps, dependencies } = fakes({ present: appleEventsPresent });
  createBundle("release", "/app", dependencies);
  const written = steps.findIndex((step) => step.startsWith(`write ${entitlementsFile} `));
  assert.equal(written, steps.length - 2);
  assert.equal(
    steps.at(-1),
    `codesign --force --sign - --options runtime --entitlements ${entitlementsFile} /app/.build/bundle/Sample.app`,
  );
});

test("the debug bundle writes no entitlements file and gets no entitlements, though its template sends Apple Events", () => {
  const { steps, dependencies } = fakes({ present: appleEventsPresent });
  createBundle("debug", "/app", dependencies);
  assert.ok(!steps.some((step) => step.includes("entitlements")));
  assert.equal(steps.at(-1), "codesign --force --sign - /app/.build/bundle/Sample Dev.app");
});

test("a hardened bundle whose template does not send Apple Events gets no entitlements", () => {
  const { steps, dependencies } = fakes();
  createBundle("release", "/app", dependencies);
  assert.ok(!steps.some((step) => step.includes("entitlements")));
  assert.equal(steps.at(-1), "codesign --force --sign - --options runtime /app/.build/bundle/Sample.app");
});

test("takes the identity from local.env when the variable is not set", () => {
  const { steps, dependencies } = fakes({ local: 'SIGNING_IDENTITY="Sample Signing"\n', keychain });
  createBundle("debug", "/app", dependencies);
  assert.ok(steps.at(-1)?.startsWith(`codesign --force --sign ${"A".repeat(40)} /app/`));
});

test("builds nothing when the keychain does not hold exactly one certificate of that name", () => {
  for (const identity of ["Sample", "sample signing", "Sample Signing Three", "Twice", "A".repeat(40)]) {
    const { steps, dependencies } = fakes({ identity, keychain });
    assert.throws(() => createBundle("debug", "/app", dependencies), /SIGNING_IDENTITY/, identity);
    assert.deepEqual(steps, [findIdentity]);
  }
});

test("runs nothing when the identity may not be a name", () => {
  for (const identity of ["Sample\nSigning", "-", "adhoc"]) {
    const { steps, dependencies } = fakes({ identity, keychain });
    assert.throws(() => createBundle("debug", "/app", dependencies), /SIGNING_IDENTITY may not/, identity);
    assert.deepEqual(steps, []);
  }
});

test("an argument other than debug or release prints the usage", () => {
  const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));
  for (const args of [[], ["fast"]]) {
    const outcome = spawnSync(process.execPath, [main, ...args], { encoding: "utf8" });
    assert.equal(outcome.status, 2);
    assert.match(outcome.stderr, /usage: .*debug\|release/);
  }
});
