import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { json } from "node:stream/consumers";
import { setTimeout as sleep } from "node:timers/promises";
import { field, text } from "../../src/map.ts";

type Answer = { readonly content: string } | { readonly tool: string; readonly input: object };

const question = {
  header: "Choice",
  question: "Which one?",
  options: [
    { label: "one", description: "The first" },
    { label: "two", description: "The second" },
  ],
};

const usage = { prompt_tokens: 12, completion_tokens: 3, total_tokens: 15 };

function lastUserText(request: unknown): string {
  const messages = field(request, "messages");
  const last: unknown = Array.isArray(messages) ? messages.at(-1) : undefined;
  if (field(last, "role") !== "user") return "";
  const content = field(last, "content");
  if (!Array.isArray(content)) return text(content) ?? "";
  return content.map((part) => text(field(part, "text")) ?? "").join("\n");
}

async function answer(prompt: string): Promise<Answer> {
  if (prompt.includes("RUN_DATE")) return { tool: "shell", input: { command: "date" } };
  if (prompt.includes("SPAWN_SUB"))
    return { tool: "subagent", input: { agent: "explore", description: "run date", prompt: "RUN_DATE" } };
  if (prompt.includes("ASK_FORM")) return { tool: "question", input: { questions: [question] } };
  const [, seconds] = prompt.match(/WAIT_(\d+)/) ?? [];
  if (seconds !== undefined) await sleep(Number(seconds) * 1000);
  return { content: "ok" };
}

function chunks(given: Answer): readonly object[] {
  const [delta, finish] =
    "content" in given
      ? [{ role: "assistant", content: given.content }, "stop"]
      : [
          {
            role: "assistant",
            tool_calls: [
              {
                index: 0,
                id: `call_${crypto.randomUUID()}`,
                type: "function",
                function: { name: given.tool, arguments: JSON.stringify(given.input) },
              },
            ],
          },
          "tool_calls",
        ];
  const chunk = { id: "chatcmpl-fake", object: "chat.completion.chunk", created: 0, model: "fake-1" };
  return [
    { ...chunk, choices: [{ index: 0, delta, finish_reason: null }] },
    { ...chunk, choices: [{ index: 0, delta: {}, finish_reason: finish }] },
    { ...chunk, choices: [], usage },
  ];
}

async function respond(request: IncomingMessage, response: ServerResponse): Promise<void> {
  if (request.method !== "POST" || request.url !== "/v1/chat/completions") {
    response.writeHead(404).end();
    return;
  }
  const body = await json(request);
  response.writeHead(200, { "content-type": "text/event-stream" }).flushHeaders();
  for (const chunk of chunks(await answer(lastUserText(body)))) response.write(`data: ${JSON.stringify(chunk)}\n\n`);
  response.end("data: [DONE]\n\n");
}

const [port] = process.argv.slice(2);
if (port === undefined || !/^\d+$/.test(port)) {
  console.error("usage: fake-model.ts <port>");
  process.exit(2);
}

const server = createServer((request, response) => {
  respond(request, response).catch((error: unknown) => response.destroy(error instanceof Error ? error : undefined));
});
server.listen(Number(port), "127.0.0.1", () => {
  const address = server.address();
  if (address !== null && typeof address === "object") process.send?.(address.port);
});
