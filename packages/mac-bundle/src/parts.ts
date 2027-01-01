import { parseEnv } from "node:util";

export type Configuration = "debug" | "release";

export const iconName = "AppIcon";

export interface PackageDescription {
  readonly executable: string;
  readonly minimumSystemVersion: string;
}

export interface Certificate {
  readonly name: string;
  readonly hash: string;
}

const adHocNames: ReadonlySet<string> = new Set(["-", "adhoc"]);

interface DumpedPackage {
  readonly platforms: readonly { readonly platformName: string; readonly version: string }[];
  readonly products: readonly { readonly name: string; readonly type: { readonly executable?: null } }[];
}

const xmlEntities: Readonly<Record<string, string>> = {
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&apos;",
};

export function parseConfiguration(args: readonly string[]): Configuration | undefined {
  const [configuration] = args;
  return args.length === 1 && (configuration === "debug" || configuration === "release") ? configuration : undefined;
}

export function productName(productFile: string): string {
  const name = parseEnv(productFile).PRODUCT_NAME;
  if (!name) throw new Error("apps/mac/product.env has no PRODUCT_NAME");
  return name;
}

export function bundleName(product: string, configuration: Configuration): string {
  return configuration === "debug" ? `${product} Dev` : product;
}

export function identifierPrefix(variable: string | undefined, localFile: string | undefined): string {
  const prefix = variable || parseEnv(localFile ?? "").BUNDLE_ID_PREFIX;
  if (!prefix)
    throw new Error("no bundle identifier prefix; set BUNDLE_ID_PREFIX in the environment or in apps/mac/local.env");
  if (!/^[A-Za-z0-9.-]+$/.test(prefix))
    throw new Error("BUNDLE_ID_PREFIX may hold only letters, digits, dots and hyphens");
  return prefix;
}

export function signingIdentity(variable: string | undefined, localFile: string | undefined): string | undefined {
  const name = variable || parseEnv(localFile ?? "").SIGNING_IDENTITY;
  if (!name) return undefined;
  if (/[\r\n]/.test(name)) throw new Error("SIGNING_IDENTITY may not hold a line break");
  if (adHocNames.has(name)) throw new Error(`SIGNING_IDENTITY may not be ${name}; leave it out to sign ad hoc`);
  return name;
}

export function findCertificate(name: string, identityListing: string): Certificate {
  const identities = identityListing.matchAll(/^ *\d+\) (?<hash>[0-9A-F]{40}) "(?<held>.*)"$/gm);
  const hashes = new Set([...identities].flatMap(({ groups }) => (groups?.held === name ? [groups.hash] : [])));
  const [hash] = hashes;
  if (hash === undefined)
    throw new Error("SIGNING_IDENTITY names no valid code signing certificate in the keychain; see docs/signing.md");
  if (hashes.size > 1) throw new Error("SIGNING_IDENTITY names more than one code signing certificate in the keychain");
  return { name, hash };
}

export function bundleIdentifier(prefix: string, name: string): string {
  return `${prefix}.${name.toLowerCase().replaceAll(" ", "-")}`;
}

export function readPackageDescription(dump: string): PackageDescription {
  const { platforms, products }: DumpedPackage = JSON.parse(dump);
  const executables = products.filter(({ type }) => "executable" in type).map(({ name }) => name);
  const [executable] = executables;
  if (executable === undefined || executables.length > 1)
    throw new Error(`Package.swift needs one executable product, and declares: ${executables.join(", ") || "none"}`);
  const macos = platforms.find(({ platformName }) => platformName === "macos");
  if (macos === undefined) throw new Error("Package.swift names no macos version in its platforms");
  return { executable, minimumSystemVersion: macos.version };
}

export function fillTemplate(template: string, values: Readonly<Record<string, string>>): string {
  return template.replace(/@([A-Z_]+)@/g, (placeholder, name: string) => {
    const value = values[name];
    if (value === undefined) throw new Error(`the template has the unknown placeholder ${placeholder}`);
    return value.replace(/[&<>"']/g, (character) => xmlEntities[character] ?? character);
  });
}
