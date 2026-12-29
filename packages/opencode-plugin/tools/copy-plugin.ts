import { cpSync, lstatSync, mkdirSync, readdirSync, readFileSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const pluginFolder = dirname(dirname(fileURLToPath(import.meta.url)));

export function copyPlugin(destination: string, source = pluginFolder): void {
  const manifest = join(source, "package.json");
  refuseSymbolicLinks(manifest);
  const { files }: { readonly files: readonly string[] } = JSON.parse(readFileSync(manifest, "utf8"));
  for (const entry of files) refuseSymbolicLinks(join(source, entry));

  mkdirSync(dirname(destination), { recursive: true });
  mkdirSync(destination);
  try {
    for (const entry of ["package.json", ...files])
      cpSync(join(source, entry), join(destination, entry), { recursive: true });
  } catch (error) {
    rmSync(destination, { recursive: true, force: true });
    throw error;
  }
}

function refuseSymbolicLinks(path: string): void {
  const entry = lstatSync(path);
  if (entry.isSymbolicLink()) throw new Error(`${path} is a symbolic link, which the plugin may not ship`);
  if (entry.isDirectory()) for (const name of readdirSync(path)) refuseSymbolicLinks(join(path, name));
}
