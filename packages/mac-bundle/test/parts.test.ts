import assert from "node:assert/strict";
import { describe, test } from "node:test";
import {
  bundleIdentifier,
  bundleName,
  fillTemplate,
  identifierPrefix,
  parseConfiguration,
  readPackageDescription,
  signingIdentity,
} from "../src/parts.ts";

interface Description {
  readonly products?: readonly string[];
  readonly libraries?: readonly string[];
  readonly targets?: readonly string[];
  readonly platforms?: readonly { readonly platformName: string; readonly version: string }[];
}

const macos = { platformName: "macos", version: "27.0" };
const describePackage = ({
  products = ["SampleMain"],
  libraries = [],
  targets = ["SampleMain"],
  platforms = [macos],
}: Description): string =>
  JSON.stringify({
    platforms,
    products: [
      ...products.map((name) => ({ name, targets: [name], type: { executable: null } })),
      ...libraries.map((name) => ({ name, targets: [name], type: { library: ["automatic"] } })),
    ],
    targets: [
      { name: "SampleCore", type: "regular" },
      ...targets.map((name) => ({ name, type: "executable" })),
      { name: "SampleCoreTests", type: "test" },
    ],
  });

test("only debug and release are configurations", () => {
  assert.equal(parseConfiguration(["debug"]), "debug");
  assert.equal(parseConfiguration(["release"]), "release");
  for (const args of [[], ["Debug"], ["fast"], ["debug", "release"]])
    assert.equal(parseConfiguration(args), undefined, args.join(" "));
});

test("the name and the identifier differ between debug and release", () => {
  assert.equal(bundleName("Sample", "debug"), "Sample Dev");
  assert.equal(bundleName("Sample", "release"), "Sample");
  assert.equal(bundleIdentifier("com.example", "Sample Dev"), "com.example.sample-dev");
  assert.equal(bundleIdentifier("com.example", "Sample"), "com.example.sample");
});

describe("the identifier prefix", () => {
  test("comes from the variable before the file", () => {
    assert.equal(identifierPrefix("dev.variable", "BUNDLE_ID_PREFIX=dev.file\n"), "dev.variable");
    assert.equal(identifierPrefix(undefined, "BUNDLE_ID_PREFIX=dev.file\n"), "dev.file");
    assert.equal(identifierPrefix("", "BUNDLE_ID_PREFIX=dev.file\n"), "dev.file");
  });

  test("is required, and the message names both places", () => {
    for (const file of [undefined, "", "BUNDLE_ID_PREFIX=\n"])
      assert.throws(() => identifierPrefix(undefined, file), /BUNDLE_ID_PREFIX.*apps\/mac\/local\.env/);
  });

  test("may hold only letters, digits, dots and hyphens", () => {
    assert.equal(identifierPrefix("dev.Example-1", undefined), "dev.Example-1");
    for (const prefix of ["dev example", "dev/example", "dev&example", "dev.example\n"])
      assert.throws(() => identifierPrefix(prefix, undefined), /letters, digits, dots and hyphens/);
  });
});

describe("the signing identity", () => {
  test("comes from the variable before the file, and is optional", () => {
    assert.equal(signingIdentity("Variable", "SIGNING_IDENTITY=File\n"), "Variable");
    for (const variable of [undefined, ""])
      assert.equal(signingIdentity(variable, "SIGNING_IDENTITY=Sample Signing\n"), "Sample Signing");
    for (const file of [undefined, "", "SIGNING_IDENTITY=\n", "# SIGNING_IDENTITY=File\n"])
      assert.equal(signingIdentity(undefined, file), undefined);
  });

  test("is refused with a line break", () => {
    for (const name of ["Sample\nSigning", "Sample\r", "\n"])
      assert.throws(() => signingIdentity(name, undefined), /SIGNING_IDENTITY.*line break/);
    assert.throws(() => signingIdentity(undefined, 'SIGNING_IDENTITY="Sample\nSigning"\n'), /line break/);
  });
});

test("a name that means ad hoc is refused as the signing identity", () => {
  for (const name of ["-", "adhoc"]) assert.throws(() => signingIdentity(name, undefined), /SIGNING_IDENTITY may not/);
});

describe("the package description", () => {
  test("gives the executable and the macOS version", () => {
    const ios = { platformName: "ios", version: "26.0" };
    assert.deepEqual(readPackageDescription(describePackage({ platforms: [ios, macos] })), {
      executable: "SampleMain",
      minimumSystemVersion: "27.0",
    });
  });

  test("gives the declared product when the package has two executable targets", () => {
    assert.equal(
      readPackageDescription(describePackage({ targets: ["SampleMain", "OtherMain"] })).executable,
      "SampleMain",
    );
  });

  test("ignores a library product", () => {
    assert.equal(readPackageDescription(describePackage({ libraries: ["SampleKit"] })).executable, "SampleMain");
  });

  for (const [state, description, message] of [
    [
      "two executable products",
      { products: ["SampleMain", "OtherMain"] },
      /one executable product.*SampleMain, OtherMain/,
    ],
    ["no declared product", { products: [], libraries: ["SampleKit"] }, /one executable product.*none/],
    ["no macos entry", { platforms: [] }, /macos/],
  ] satisfies [string, Description, RegExp][]) {
    test(`fails with ${state}`, () => {
      assert.throws(() => readPackageDescription(describePackage(description)), message);
    });
  }
});

describe("the template", () => {
  test("is filled with escaped values, and no placeholder is left", () => {
    assert.equal(
      fillTemplate("<a>@NAME@</a><b>@ID@</b><c>@NAME@</c>", { NAME: `A & B <"'> @ID@`, ID: "$&" }),
      "<a>A &amp; B &lt;&quot;&apos;&gt; @ID@</a><b>$&amp;</b><c>A &amp; B &lt;&quot;&apos;&gt; @ID@</c>",
    );
  });

  test("fails on a placeholder without a value", () => {
    assert.throws(() => fillTemplate("<a>@OTHER@</a>", { NAME: "Sample" }), /@OTHER@/);
  });
});
