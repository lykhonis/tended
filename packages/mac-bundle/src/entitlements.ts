const appleEvents = "com.apple.security.automation.apple-events";
export type Entitlement = typeof appleEvents;

const appleEventsUsageKey = "<key>NSAppleEventsUsageDescription</key>";

export function entitlementsOfTemplate(template: string): readonly Entitlement[] {
  return template.includes(appleEventsUsageKey) ? [appleEvents] : [];
}

export function entitlementsText(entitlements: readonly Entitlement[]): string {
  const entries = entitlements.flatMap((entitlement) => [`\t<key>${entitlement}</key>`, "\t<true/>"]);
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
    '<plist version="1.0">',
    "<dict>",
    ...entries,
    "</dict>",
    "</plist>",
    "",
  ].join("\n");
}
