export const messageOf = (error: unknown): string => (error instanceof Error ? error.message : String(error));

export function fail(message: string, code: number): never {
  console.error(`mac-bundle: ${message}`);
  process.exit(code);
}
