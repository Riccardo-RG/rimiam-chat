import { createServer, createConnection } from "node:net";
import { once } from "node:events";
import { mkdtemp, rmdir } from "node:fs/promises";
import type { projectContext } from "./local.ts";

// One process holds the session. A second process can only read this projection.
// Private temporary directory, Unix socket, no TCP listener and no persistent token.
export async function grantContext(
  read: () => Promise<ReturnType<typeof projectContext>>,
) {
  const dir = await mkdtemp("/tmp/rimiam-mcp-");
  const socket = dir + "/read";
  let active = true;
  const server = createServer((client) => {
    client.on("error", () => client.destroy());
    client.setTimeout(9500, () => client.destroy());
    void read().then(
      (value) => {
        if (active) client.end(JSON.stringify(value));
        else client.destroy();
      },
      () => client.destroy(),
    );
  });
  server.maxConnections = 2;
  try {
    server.listen(socket);
    await once(server, "listening");
  } catch (cause) {
    await rmdir(dir);
    throw cause;
  }
  return {
    socket,
    async close() {
      active = false;
      await new Promise<void>((done) => server.close(() => done()));
      await rmdir(dir);
    },
  };
}
export function readGrant(path: string): Promise<string> {
  if (!/^\/tmp\/rimiam-mcp-[a-zA-Z0-9]{6}\/read$/.test(path))
    throw new Error("Unrecognized grant");
  return new Promise((resolve, reject) => {
    const socket = createConnection(path);
    const chunks: Buffer[] = [];
    let size = 0;
    socket.on("data", (chunk) => {
      size += chunk.length;
      if (size > 256 * 1024) socket.destroy(new Error("Projection too large"));
      else chunks.push(typeof chunk === "string" ? Buffer.from(chunk) : chunk);
    });
    socket.setTimeout(10000, () => socket.destroy(new Error("Timeout")));
    socket.on("error", reject);
    socket.on("end", () => {
      if (!size) reject(new Error("Revoked"));
      else resolve(Buffer.concat(chunks).toString("utf8"));
    });
  });
}
