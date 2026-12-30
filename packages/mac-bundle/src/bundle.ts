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

export interface BundleParts {
  readonly name: string;
  readonly executable: string | undefined;
  readonly plugin: boolean;
}

export function createBundle(configuration: Configuration, appFolder: string, dependencies: Dependencies): string {
  return assembleBundle(configuration, appFolder, dependencies).path;
}

function readRequired(files: Files, appFolder: string, name: string): string {
  const text = files.read(join(appFolder, name));
  if (text === undefined) throw new Error(`apps/mac/${name} is missing`);
  return text;
}

export function assembleBundle(configuration: Configuration, appFolder: string, dependencies: Dependencies): Bundle {
  const name = bundleName(productName(readRequired(dependencies.files, appFolder, "product.env")), configuration);
  return assemble({ name, executable: undefined, plugin: true }, configuration, appFolder, dependencies);
}

export function assemble(
  parts: BundleParts,
  configuration: Configuration,
  appFolder: string,
  { prefix, run, capture, files, copyPlugin }: Dependencies,
): Bundle {
  const identifier = bundleIdentifier(identifierPrefix(prefix, files.read(join(appFolder, "local.env"))), parts.name);
  const description = readPackageDescription(capture("swift", ["package", "dump-package"]));
  const executable = parts.executable ?? description.executable;
  const { minimumSystemVersion } = description;

  const build = ["build", "--configuration", configuration, "--product", executable];
  run("swift", build);
  const binaries = capture("swift", [...build, "--show-bin-path"]).trim();

  const bundle = join(appFolder, ".build", "bundle", `${parts.name}.app`);
  const contents = join(bundle, "Contents");
  const infoFile = join(contents, "Info.plist");
  files.remove(bundle);
  files.createFolder(join(contents, "MacOS"));
  const executablePath = join(contents, "MacOS", executable);
  files.copy(join(binaries, executable), executablePath);
  files.write(
    infoFile,
    fillTemplate(readRequired(files, appFolder, "Info.plist.template"), {
      BUNDLE_NAME: parts.name,
      BUNDLE_ID: identifier,
      EXECUTABLE: executable,
      MINIMUM_SYSTEM_VERSION: minimumSystemVersion,
      ICON_NAME: iconName,
    }),
  );
  run("plutil", ["-lint", "-s", infoFile]);
  if (parts.plugin) copyPlugin(join(contents, "Resources", "plugin"));
  const resources = join(contents, "Resources");
  files.createFolder(resources);
  const iconInfo = join(appFolder, ".build", "bundle", `${parts.name}.assets.plist`);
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
