import assert from "node:assert/strict";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";
import { copyPlugin } from "../tools/copy-plugin.ts";

const plugin = dirname(dirname(fileURLToPath(import.meta.url)));
const root = mkdtempSync(join(tmpdir(), "copy-plugin."));
after(() => rmSync(root, { recursive: true, force: true }));

test("copies package.json and src/ and nothing else", () => {
  for (const name of ["test", "tools", "project.json", "tsconfig.json"]) assert.ok(existsSync(join(plugin, name)));

  const destination = join(root, "new", "plugin");
  copyPlugin(destination);

  assert.deepEqual(readdirSync(destination).sort(), ["package.json", "src"]);
  assert.deepEqual(readdirSync(join(destination, "src")).sort(), readdirSync(join(plugin, "src")).sort());
  for (const file of ["package.json", "src/index.ts", "src/tui.ts"])
    assert.deepEqual(readFileSync(join(destination, file)), readFileSync(join(plugin, file)));
});

for (const [place, link] of [
  ["in src/", "src/link.ts"],
  ["in a folder below src/", "src/below/link.ts"],
  ["in place of src/", "src"],
  ["in place of package.json", "package.json"],
] satisfies [string, string][]) {
  test(`refuses a symbolic link ${place} and leaves nothing behind`, () => {
    const source = mkdtempSync(join(root, "source."));
    cpSync(join(plugin, "package.json"), join(source, "package.json"));
    cpSync(join(plugin, "src"), join(source, "src"), { recursive: true });
    rmSync(join(source, link), { recursive: true, force: true });
    mkdirSync(dirname(join(source, link)), { recursive: true });
    symlinkSync(join(plugin, link === "src" ? "src" : "package.json"), join(source, link));

    const parent = mkdtempSync(join(root, "destination."));
    assert.throws(() => copyPlugin(join(parent, "plugin"), source), /symbolic link/);
    assert.deepEqual(readdirSync(parent), []);
  });
}

test("refuses a destination that exists and leaves it as it is", () => {
  const destination = mkdtempSync(join(root, "existing."));
  assert.throws(() => copyPlugin(destination), { code: "EEXIST" });
  assert.deepEqual(readdirSync(destination), []);
});
