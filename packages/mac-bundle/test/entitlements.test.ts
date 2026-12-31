import assert from "node:assert/strict";
import { test } from "node:test";
import { entitlementsOfTemplate, entitlementsText } from "../src/entitlements.ts";

const appleEvents = "com.apple.security.automation.apple-events";

test("the entitlements file is a property list with the one key, set to true", () => {
  assert.equal(
    entitlementsText([appleEvents]),
    [
      '<?xml version="1.0" encoding="UTF-8"?>',
      '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
      '<plist version="1.0">',
      "<dict>",
      `\t<key>${appleEvents}</key>`,
      "\t<true/>",
      "</dict>",
      "</plist>",
      "",
    ].join("\n"),
  );
});

test("a template that holds the key for Apple Events asks for the Apple Events entitlement, and no other template does", () => {
  assert.deepEqual(
    entitlementsOfTemplate("<dict>\n<key>NSAppleEventsUsageDescription</key>\n<string>Sample</string>\n</dict>"),
    [appleEvents],
  );
  assert.deepEqual(entitlementsOfTemplate("<key>CFBundleName</key>\n<string>Sample</string>"), []);
  assert.deepEqual(entitlementsOfTemplate("NSAppleEventsUsageDescription"), []);
});
