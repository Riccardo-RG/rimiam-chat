import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { resolve } from "node:path";

export async function selectedNote(path: string) {
  const client = new Client({ name: "rimiam-note-reader", version: "0.1.0" });
  const uri = "rimiam-note://local/selection";
  try {
    await client.connect(
      new StdioClientTransport({
        command: process.execPath,
        args: ["--import", "tsx", "scripts/mcp/resource.ts", resolve(path)],
        stderr: "ignore",
      }),
      { timeout: 8000 },
    );
    const response = await client.readResource({ uri }, { timeout: 8000 });
    const first = response.contents[0];
    if (
      response.contents.length !== 1 ||
      first.uri !== uri ||
      !("text" in first) ||
      first.mimeType !== "text/plain"
    )
      throw new Error("Unexpected resource");
    return first.text;
  } finally {
    await client.close();
  }
}
