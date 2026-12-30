import { fork } from "node:child_process";
import { once } from "node:events";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

export function sandboxFolder(): string {
  const { TRACKER_SANDBOX: sandbox } = process.env;
  if (sandbox === undefined) throw new Error("this runs only inside opencode-sandbox");
  return sandbox;
}

async function startFakeModel(sandbox: string): Promise<number> {
  const model = fork(fileURLToPath(new URL("./fake-model.ts", import.meta.url)), ["0"], {
    detached: true,
    stdio: ["ignore", "inherit", "inherit", "ipc"],
  });
  writeFileSync(join(sandbox, "model.pid"), `${model.pid}\n`);
  const [port]: readonly unknown[] = await once(model, "message", { signal: AbortSignal.timeout(10_000) });
  if (typeof port !== "number") throw new Error("the fake model names no port");
  model.disconnect();
  model.unref();
  return port;
}

export function writeJSON(file: string, content: object): void {
  writeFileSync(file, `${JSON.stringify(content, null, 2)}\n`, { mode: 0o600 });
}

/** Makes the fake model the default of the separate opencode. It needs no sign-in and costs nothing. */
export async function configureFakeModel(sandbox: string, config: string): Promise<void> {
  const port = await startFakeModel(sandbox);
  writeJSON(join(config, "opencode.jsonc"), {
    model: "fake/fake-1",
    providers: {
      fake: {
        package: "@opencode/ai/providers/openai-compatible",
        settings: { baseURL: `http://127.0.0.1:${port}/v1`, apiKey: "none" },
        models: { "fake-1": { name: "Fake 1" } },
      },
    },
    permissions: [{ action: "shell", resource: "*", effect: "ask" }],
  });
}

export async function setUp(): Promise<void> {
  const sandbox = sandboxFolder();
  const config = join(sandbox, "config", "opencode");
  const project = join(sandbox, "project");
  for (const folder of [config, project]) mkdirSync(folder, { recursive: true, mode: 0o700 });
  await configureFakeModel(sandbox, config);
  console.log(`The separate opencode is in ${sandbox}
To send it a prompt, run this in another terminal:
  ${join(sandbox, "bin", "opencode")} ${project}`);
}

if (import.meta.main) await setUp();
