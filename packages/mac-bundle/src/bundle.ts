import { join } from "node:path";
import {
  bundleIdentifier,
  bundleName,
  type Configuration,
  fillTemplate,
  iconName,
  identifierPrefix,
  productName,
  readPackageDescription,
} from "./parts.ts";

export interface Files {
  readonly read: (path: string) => string | undefined;
  readonly write: (path: string, text: string) => void;
  readonly copy: (from: string, to: string) => void;
  readonly createFolder: (path: string) => void;
  readonly remove: (path: string) => void;
}

export interface Dependencies {
  readonly prefix: string | undefined;
  readonly run: (command: string, args: readonly string[]) => void;
  readonly capture: (command: string, args: readonly string[]) => string;
  readonly files: Files;
  readonly copyPlugin: (destination: string) => void;
}

export interface Bundle {
  readonly path: string;
  readonly executablePath: string;
}

export function createBundle(configuration: Configuration, appFolder: string, dependencies: Dependencies): string {
  return assembleBundle(configuration, appFolder, dependencies).path;
}

export function assembleBundle(
  configuration: Configuration,
  appFolder: string,
  { prefix, run, capture, files, copyPlugin }: Dependencies,
): Bundle {
  const readRequired = (name: string): string => {
    const text = files.read(join(appFolder, name));
    if (text === undefined) throw new Error(`apps/mac/${name} is missing`);
    return text;
  };

  const name = bundleName(productName(readRequired("product.env")), configuration);
  const identifier = bundleIdentifier(identifierPrefix(prefix, files.read(join(appFolder, "local.env"))), name);
  const { executable, minimumSystemVersion } = readPackageDescription(capture("swift", ["package", "dump-package"]));

  const build = ["build", "--configuration", configuration, "--product", executable];
  run("swift", build);
  const binaries = capture("swift", [...build, "--show-bin-path"]).trim();

  const bundle = join(appFolder, ".build", "bundle", `${name}.app`);
  const contents = join(bundle, "Contents");
  const infoFile = join(contents, "Info.plist");
  files.remove(bundle);
  files.createFolder(join(contents, "MacOS"));
  const executablePath = join(contents, "MacOS", executable);
  files.copy(join(binaries, executable), executablePath);
  files.write(
    infoFile,
    fillTemplate(readRequired("Info.plist.template"), {
      BUNDLE_NAME: name,
      BUNDLE_ID: identifier,
      EXECUTABLE: executable,
      MINIMUM_SYSTEM_VERSION: minimumSystemVersion,
      ICON_NAME: iconName,
    }),
  );
  run("plutil", ["-lint", "-s", infoFile]);
  copyPlugin(join(contents, "Resources", "plugin"));
  const resources = join(contents, "Resources");
  files.createFolder(resources);
  const iconInfo = join(appFolder, ".build", "bundle", `${name}.assets.plist`);
  run("xcrun", [
    "actool",
    join(appFolder, "Assets", `${iconName}.icon`),
    join(appFolder, "Assets", "Symbols.xcassets"),
    "--compile",
    resources,
    "--app-icon",
    iconName,
    "--platform",
    "macosx",
    "--minimum-deployment-target",
    minimumSystemVersion,
    "--output-partial-info-plist",
    iconInfo,
    "--output-format",
    "human-readable-text",
    "--errors",
    "--warnings",
  ]);
  if (capture("plutil", ["-extract", "CFBundleIconName", "raw", "-o", "-", iconInfo]).trim() !== iconName)
    throw new Error(`actool compiled no icon named ${iconName}`);
  run("codesign", ["--force", "--sign", "-", bundle]);
  return { path: bundle, executablePath };
}
