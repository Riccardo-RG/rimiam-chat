import { expect, it, vi } from "vitest";
import { body, endpoint } from "../src/server/http";

vi.mock("../src/server/auth.ts", () => ({ auth: {} }));

function incoming() {
  const abort = new AbortController();
  let writer!: ReadableStreamDefaultController<Uint8Array>;
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      writer = controller;
      controller.enqueue(new TextEncoder().encode("{"));
    },
  });
  const init = {
    method: "POST",
    body: stream,
    signal: abort.signal,
    duplex: "half",
  };
  return {
    request: new Request("http://localhost/api/test", init),
    abort,
    writer,
  };
}

it.each(["ECONNRESET", "AbortError"])(
  "handles a disconnected %s before running any command",
  async (code) => {
    const { request, abort, writer } = incoming();
    const command = vi.fn();
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    try {
      const response = endpoint(async () => command(await body(request)));
      abort.abort();
      writer.error(
        code === "AbortError"
          ? abort.signal.reason
          : Object.assign(new Error("aborted"), { code }),
      );
      const result = await response;
      expect(result.status).toBe(400);
      expect(await result.json()).toEqual({ error: "INVALID_REQUEST" });
      expect(command).not.toHaveBeenCalled();
      expect(log).not.toHaveBeenCalled();
      expect(request.body!.locked).toBe(false);
    } finally {
      log.mockRestore();
    }
  },
);

it("keeps a genuine stream error observable even if the request was cancelled", async () => {
  const { request, abort, writer } = incoming();
  const read = body(request);
  abort.abort();
  const cause = new Error("unexpected stream failure");
  writer.error(cause);
  await expect(read).rejects.toBe(cause);
});

it("does not mistake a connection reset without cancellation for a client disconnect", async () => {
  const { request, writer } = incoming();
  const read = body(request);
  const cause = Object.assign(new Error("upstream reset"), {
    code: "ECONNRESET",
  });
  writer.error(cause);
  await expect(read).rejects.toBe(cause);
});
