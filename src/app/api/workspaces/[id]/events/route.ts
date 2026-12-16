import { actorFrom, endpoint } from "@/server/http";
import { currentRevision } from "@/server/queries";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  let actor: string;
  let initial: number;
  try {
    actor = await actorFrom(request);
    initial = await currentRevision(actor, id);
  } catch (error) {
    return endpoint(async () => {
      throw error;
    });
  }
  const encoder = new TextEncoder();
  let stopped = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let close: () => void = () => {};
  const stream = new ReadableStream({
    start(controller) {
      let cursor = -1;
      close = () => {
        if (stopped) return;
        stopped = true;
        if (timer) clearTimeout(timer);
        request.signal.removeEventListener("abort", close);
        try {
          controller.close();
        } catch {}
      };
      request.signal.addEventListener("abort", close, { once: true });
      if (request.signal.aborted) {
        close();
        return;
      }
      function publish(revision: number) {
        if (stopped) return;
        if (revision !== cursor) {
          controller.enqueue(
            encoder.encode(
              `id: ${revision}\ndata: ${JSON.stringify({ revision })}\n\n`,
            ),
          );
          cursor = revision;
        } else controller.enqueue(encoder.encode(": heartbeat\n\n"));
        timer = setTimeout(tick, 1000);
      }
      async function tick() {
        if (stopped) return;
        try {
          // Session and membership are checked on every delivery batch, not just connection creation.
          const currentActor = await actorFrom(request);
          if (currentActor !== actor) {
            close();
            return;
          }
          publish(await currentRevision(actor, id));
        } catch {
          close();
          return;
        }
      }
      // The first delivery was authorized immediately before creating the stream.
      publish(initial);
    },
    cancel() {
      close();
    },
  });
  return new Response(stream, {
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-store, no-transform",
      Connection: "keep-alive",
      "X-Accel-Buffering": "no",
    },
  });
}
