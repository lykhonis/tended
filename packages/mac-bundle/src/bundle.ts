import { join } from "node:path";
import { entitlementsOfTemplate, entitlementsText } from "./entitlements.ts";
import {
  bundleIdentifier,
  bundleName,
  type Certificate,
  type Configuration,
  fillTemplate,
  findCertificate,
  iconName,
  identifierPrefix,
  productName,
  readPackageDescription,
  signingIdentity,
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
  readonly identity: string | undefined;
  readonly run: (command: string, args: readonly string[]) => void;
  readonly capture: (command: string, args: readonly string[]) => string;
  readonly files: Files;
  readonly copyPlugin: (destination: string) => void;
}

export interface Bundle {
  readonly path: string;
  readonly executablePath: string;
  readonly identifier: string;
  readonly certificate: Certificate | undefined;
}

export interface BundleParts {
  readonly name: string;
  readonly executable: string | undefined;
  readonly plugin: boolean;
  readonly hardenedRuntime: boolean;
  readonly resources: Readonly<Record<string, string>>;
}

export function createBundle(configuration: Configuration, appFolder: string, dependencies: Dependencies): string {
  return assembleBundle(configuration, appFolder, dependencies).path;
}

export function readRequired(files: Files, appFolder: string, name: string): string {
  const text = files.read(join(appFolder, name));
  if (text === undefined) throw new Error(`apps/mac/${name} is missing`);
  return text;
}

export function assembleBundle(configuration: Configuration, appFolder: string, dependencies: Dependencies): Bundle {
  const name = bundleName(productName(readRequired(dependencies.files, appFolder, "product.env")), configuration);
  const parts = {
    name,
    executable: undefined,
    plugin: true,
    hardenedRuntime: configuration === "release",
    resources: {},
  };
  return assemble(parts, configuration, appFolder, dependencies);
}

export function assemble(
  parts: BundleParts,
  configuration: Configuration,
  appFolder: string,
  { prefix, identity, run, capture, files, copyPlugin }: Dependencies,
): Bundle {
  const localFile = files.read(join(appFolder, "local.env"));
  const identifier = bundleIdentifier(identifierPrefix(prefix, localFile), parts.name);
  const signer = signingIdentity(identity, localFile);
  const certificate =
    signer === undefined
      ? undefined
      : findCertificate(signer, capture("security", ["find-identity", "-v", "-p", "codesigning"]));
  const description = readPackageDescription(capture("swift", ["package", "dump-package"]));
  const executable = parts.executable ?? description.executable;
  const { minimumSystemVersion } = description;

  const build = ["build", "--configuration", configuration, "--product", executable];
  run("swift", build);
  const binaries = capture("swift", [...build, "--show-bin-path"]).trim();

  const bundleFolder = join(appFolder, ".build", "bundle");
  const bundle = join(bundleFolder, `${parts.name}.app`);
  const contents = join(bundle, "Contents");
  const infoFile = join(contents, "Info.plist");
  files.remove(bundle);
  files.createFolder(join(contents, "MacOS"));
  const executablePath = join(contents, "MacOS", executable);
  files.copy(join(binaries, executable), executablePath);
  const template = readRequired(files, appFolder, "Info.plist.template");
  files.write(
    infoFile,
    fillTemplate(template, {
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
  const iconInfo = join(bundleFolder, `${parts.name}.assets.plist`);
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
  for (const [name, text] of Object.entries(parts.resources)) files.write(join(resources, name), text);
  const entitlements = parts.hardenedRuntime ? entitlementsOfTemplate(template) : [];
  const entitlementsFile = join(bundleFolder, `${parts.name}.entitlements`);
  if (entitlements.length > 0) files.write(entitlementsFile, entitlementsText(entitlements));
  const hardening = parts.hardenedRuntime ? ["--options", "runtime"] : [];
  const entitled = entitlements.length > 0 ? ["--entitlements", entitlementsFile] : [];
  run("codesign", ["--force", "--sign", certificate?.hash ?? "-", ...hardening, ...entitled, bundle]);
  return { path: bundle, executablePath, identifier, certificate };
}
