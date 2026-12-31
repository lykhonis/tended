import type { Dependencies } from "../../src/bundle.ts";

const template = "@BUNDLE_NAME@|@BUNDLE_ID@|@EXECUTABLE@|@MINIMUM_SYSTEM_VERSION@|@ICON_NAME@";
const description = JSON.stringify({
  platforms: [{ platformName: "macos", version: "27.0" }],
  products: [{ name: "SampleMain", targets: ["SampleMain"], type: { executable: null } }],
});

export interface Fakes {
  readonly folder?: string;
  readonly prefix?: string | undefined;
  readonly identity?: string;
  readonly local?: string;
  readonly iconAnswer?: string;
  readonly keychain?: string;
  readonly present?: Readonly<Record<string, string>>;
  readonly leftByApp?: Readonly<Record<string, string>>;
  readonly failing?: "build" | "open";
}

export function fakes(given: Fakes = {}): { steps: string[]; dependencies: Dependencies } {
  const { folder = "/app", identity, local, iconAnswer = "AppIcon\n", failing } = given;
  const { keychain = "     0 valid identities found\n", leftByApp = {} } = given;
  const steps: string[] = [];
  const contents = new Map([
    [`${folder}/product.env`, "PRODUCT_NAME=Sample\n"],
    [`${folder}/Info.plist.template`, template],
    ...Object.entries(given.present ?? {}),
  ]);
  if (local !== undefined) contents.set(`${folder}/local.env`, local);
  return {
    steps,
    dependencies: {
      prefix: "prefix" in given ? given.prefix : "dev.example",
      identity,
      run: (command, args) => {
        steps.push([command, ...args].join(" "));
        if (command === "open") for (const [path, text] of Object.entries(leftByApp)) contents.set(path, text);
        if (failing === "build" && args[0] === "build") throw new Error("build failed");
        if (failing === "open" && command === "open") throw new Error("open failed");
      },
      capture: (command, args) => {
        steps.push([command, ...args].join(" "));
        if (command === "plutil") return iconAnswer;
        if (command === "security") return keychain;
        return args.includes("dump-package") ? description : "/built\n";
      },
      files: {
        read: (path) => contents.get(path),
        write: (path, text) => steps.push(`write ${path} ${text}`),
        copy: (from, to) => steps.push(`copy ${from} ${to}`),
        createFolder: (path) => steps.push(`create ${path}`),
        remove: (path) => {
          steps.push(`remove ${path}`);
          contents.delete(path);
        },
      },
      copyPlugin: (destination) => steps.push(`copy plugin ${destination}`),
    },
  };
}
