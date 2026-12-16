import { constants } from "node:fs";
import { open } from "node:fs/promises";
import { isAbsolute } from "node:path";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";

const path = process.argv[2] ?? "";
const server = new McpServer({ name: "rimiam-single-note", version: "0.1.0" });
server.registerResource(
  "selected-note",
  "rimiam-note://local/selection",
  { mimeType: "text/plain" },
  async (uri) => {
    if (!isAbsolute(path) || !/\.(md|txt)$/i.test(path))
      throw new Error("Choose one text file");
    try {
      const file = await open(
        path,
        constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK,
      );
      try {
        const info = await file.stat();
        if (!info.isFile() || info.size > 8000) throw new Error();
        const bytes = Buffer.alloc(8001);
        const result = await file.read(bytes, 0, bytes.length, 0);
        if (result.bytesRead !== info.size) throw new Error();
        const text = new TextDecoder("utf-8", { fatal: true })
          .decode(bytes.subarray(0, result.bytesRead))
          .trim();
        if (!text || text.length > 2000 || text.includes("\0"))
          throw new Error();
        return { contents: [{ uri: uri.href, text, mimeType: "text/plain" }] };
      } finally {
        await file.close();
      }
    } catch {
      throw new Error("This note cannot be read");
    }
  },
);
await server.connect(new StdioServerTransport());
