import { test, expect } from "@playwright/test";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { register } from "./helpers";
import { connectAccount } from "../../scripts/mcp/local";
import { grantContext, readGrant } from "../../scripts/mcp/grant";
import { selectedNote } from "../../scripts/mcp/note";
import { writeFile, symlink } from "node:fs/promises";

test("local MCP reads only current direction, loses access on revocation and imports a private note", async ({
  page,
}, info) => {
  const email = "mcp-" + crypto.randomUUID() + "@example.test";
  await register(page, "Ada", email);
  const url = new URL(page.url());
  expect(url.hostname).toBe("127.0.0.1");
  const headers = { Origin: url.origin };
  const create = await page.request.post("/api/v1/workspaces", {
    headers,
    data: { name: "Prove locali", commandId: crypto.randomUUID() },
  });
  expect(create.ok()).toBe(true);
  const { id } = await create.json();
  const path = "/api/v1/workspaces/" + id;
  const command = async (command: Record<string, unknown>) => {
    const answer = await page.request.post(path + "/commands", {
      headers,
      data: { commandId: crypto.randomUUID(), command },
    });
    expect(answer.ok(), String(answer.status())).toBe(true);
    return (await answer.json()).result;
  };
  const actor = (await (await page.request.get("/api/auth/get-session")).json())
    .user.id;
  const goal = await command({
    type: "goal.establish",
    content: "Organizzare la prova",
  });
  await command({ type: "message.send", content: "Solo in chat." });
  const propose = async (content: string) =>
    command({
      type: "project.propose",
      kind: "decision",
      content,
      people: [actor],
      goal: { id: goal.goalId, version: 1 },
      reason: "Verifica del flusso.",
    });
  const approved = await propose("Aprire la prova a tre gruppi.");
  const project = await (await page.request.get(path + "/project")).json();
  await command({
    type: "project.approve",
    proposalId: approved.proposalId,
    expectedAccessRevision: project.accessRevision,
    representedPersonId: actor,
    confirmExactContent: true,
  });
  await propose("Proposta in sospeso");
  const account = await connectAccount(
    Number(url.port),
    email,
    "Local-test-password-2026!",
  );
  const grant = await grantContext(() => account.context(id));
  const client = new Client({ name: "local-test", version: "0.1.0" });
  try {
    await client.connect(
      new StdioClientTransport({
        command: process.execPath,
        args: ["--import", "tsx", "scripts/mcp/server.ts", grant.socket],
      }),
    );
    const tools = await client.listTools();
    expect(tools.tools.map((tool) => tool.name)).toEqual([
      "read_workspace_direction",
    ]);
    const call = () =>
      client.callTool({ name: "read_workspace_direction", arguments: {} });
    const first = await call();
    expect(first.isError).toBeFalsy();
    expect(JSON.parse((first.content as { text: string }[])[0].text)).toEqual({
      goal: { content: "Organizzare la prova", version: 1 },
      decisions: [
        {
          content: "Aprire la prova a tre gruppi.",
          adoptedAt: expect.any(String),
        },
      ],
    });
    const file = info.outputPath("note.md");
    await writeFile(file, "Solo nel Diario personale");
    const link = info.outputPath("link.md");
    await symlink(file, link);
    await expect(selectedNote(link)).rejects.toThrow();
    const text = await selectedNote(file);
    const receipt = await account.savePrivateNote(text);
    expect(receipt.linked).toBe(false);
    const personal = await (
      await page.request.get("/api/v1/personal-space")
    ).json();
    await expect(account.context(personal.id)).rejects.toThrow();
    const diary = await (
      await page.request.get("/api/v1/workspaces/" + personal.id + "/diary")
    ).json();
    expect(diary.entries).toMatchObject([
      { body: text, individuallyLinked: false },
    ]);
    expect((await call()).content).toEqual(first.content);
    await command({ type: "workspace.delete", confirmed: true });
    expect((await call()).isError).toBe(true);
  } finally {
    await client.close();
    await grant.close();
    await account.close();
  }
  await expect(readGrant(grant.socket)).rejects.toThrow();
});
