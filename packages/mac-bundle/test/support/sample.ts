import type { Dependencies } from "../../src/bundle.ts";

const description = JSON.stringify({
  platforms: [{ platformName: "macos", version: "27.0" }],
  products: [{ name: "SampleMain", targets: ["SampleMain"], type: { executable: null } }],
});

export function sampleDependencies(steps: string[], failBuild = false, folder = "/app"): Dependencies {
  const contents = new Map([
    [`${folder}/product.env`, "PRODUCT_NAME=Sample\n"],
    [`${folder}/Info.plist.template`, "@BUNDLE_NAME@"],
  ]);
  return {
    prefix: "dev.example",
    run: (command, args) => {
      steps.push([command, ...args].join(" "));
      if (failBuild && args[0] === "build") throw new Error("build failed");
    },
    capture: (command, args) => {
      if (command === "plutil") return "AppIcon\n";
      return args.includes("dump-package") ? description : "/built\n";
    },
    files: {
      read: (path) => contents.get(path),
      write: () => undefined,
      copy: () => undefined,
      createFolder: () => undefined,
      remove: () => undefined,
    },
    copyPlugin: () => undefined,
  };
}
