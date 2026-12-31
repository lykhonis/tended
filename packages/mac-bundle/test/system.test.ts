import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { systemDependencies } from "../src/system.ts";

const before = process.env.SIGNING_IDENTITY;
afterEach(() => {
  if (before === undefined) delete process.env.SIGNING_IDENTITY;
  else process.env.SIGNING_IDENTITY = before;
});

test("the identity follows the environment", () => {
  process.env.SIGNING_IDENTITY = "Sample Signing";
  assert.equal(systemDependencies().identity, "Sample Signing");
  delete process.env.SIGNING_IDENTITY;
  assert.equal(systemDependencies().identity, undefined);
});
