import type { BetaContentBlock, BetaMessage } from "@anthropic-ai/sdk/resources/beta/messages/messages";

// A local stand-in for the Messages API: replays scripted messages as server-sent events so the real
// SDK's streaming client can be exercised end to end without a key or network access.

export interface RecordedRequest {
  path: string;
  headers: Headers;
  body: Record<string, unknown>;
}

export type Reply = BetaMessage | { status: number; error: { type: string; message: string } };

function sse(event: string, data: unknown): string {
  return `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;
}

function blockEvents(block: BetaContentBlock, index: number): string[] {
  switch (block.type) {
    case "text":
      return [
        sse("content_block_start", {
          type: "content_block_start",
          index,
          content_block: { type: "text", text: "", citations: null },
        }),
        sse("content_block_delta", {
          type: "content_block_delta",
          index,
          delta: { type: "text_delta", text: block.text },
        }),
        sse("content_block_stop", { type: "content_block_stop", index }),
      ];
    case "thinking":
      return [
        sse("content_block_start", {
          type: "content_block_start",
          index,
          content_block: { type: "thinking", thinking: "", signature: "" },
        }),
        sse("content_block_delta", {
          type: "content_block_delta",
          index,
          delta: { type: "signature_delta", signature: block.signature },
        }),
        sse("content_block_stop", { type: "content_block_stop", index }),
      ];
    case "server_tool_use":
      return [
        sse("content_block_start", { type: "content_block_start", index, content_block: { ...block, input: {} } }),
        sse("content_block_delta", {
          type: "content_block_delta",
          index,
          delta: { type: "input_json_delta", partial_json: JSON.stringify(block.input) },
        }),
        sse("content_block_stop", { type: "content_block_stop", index }),
      ];
    default:
      return [
        sse("content_block_start", { type: "content_block_start", index, content_block: block }),
        sse("content_block_stop", { type: "content_block_stop", index }),
      ];
  }
}

export function messageToSse(m: BetaMessage): string {
  const { content, stop_reason, stop_details, usage, ...rest } = m;
  return [
    sse("message_start", {
      type: "message_start",
      message: { ...rest, content: [], stop_reason: null, stop_details: null, usage: { ...usage, output_tokens: 1 } },
    }),
    ...content.flatMap(blockEvents),
    sse("message_delta", {
      type: "message_delta",
      delta: { stop_reason, stop_sequence: null, stop_details },
      usage: {
        output_tokens: usage.output_tokens,
        input_tokens: usage.input_tokens,
        server_tool_use: usage.server_tool_use,
      },
    }),
    sse("message_stop", { type: "message_stop" }),
  ].join("");
}

/** Sends the SSE events one at a time, `delayMs` apart: headers arrive at once, the answer trickles in. */
function trickle(sseText: string, delayMs: number): ReadableStream<Uint8Array> {
  const events = sseText.split("\n\n").filter(Boolean).map((e) => new TextEncoder().encode(`${e}\n\n`));
  return new ReadableStream({
    async pull(controller) {
      await new Promise((r) => setTimeout(r, delayMs));
      const next = events.shift();
      if (next) controller.enqueue(next);
      else controller.close();
    },
  });
}

export function startFakeAnthropic(script: Reply[], port = 0, eventDelayMs = 0) {
  const requests: RecordedRequest[] = [];
  const server = Deno.serve({ hostname: "127.0.0.1", port, onListen: () => {} }, async (req) => {
    const url = new URL(req.url);
    requests.push({ path: url.pathname, headers: req.headers, body: await req.json() });
    const reply = script.shift();
    if (reply === undefined) {
      return Response.json({ type: "error", error: { type: "api_error", message: "script exhausted" } }, {
        status: 500,
      });
    }
    if ("status" in reply) {
      return Response.json({ type: "error", error: reply.error }, { status: reply.status });
    }
    const body = eventDelayMs > 0 ? trickle(messageToSse(reply), eventDelayMs) : messageToSse(reply);
    return new Response(body, { headers: { "content-type": "text/event-stream" } });
  });
  const addr = server.addr as Deno.NetAddr;
  return { url: `http://127.0.0.1:${addr.port}`, requests, script, close: () => server.shutdown() };
}
