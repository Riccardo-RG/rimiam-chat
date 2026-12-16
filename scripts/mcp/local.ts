import { randomUUID } from "node:crypto";
import { z } from "zod";
import {
  loginResultSchema,
  loginSchema,
  personalHomeSchema,
  personalSpaceResultSchema,
  stateSchema,
} from "../../src/contracts/v1.ts";
import {
  diaryInputSchema,
  diaryReceiptSchema,
} from "../../src/contracts/diary.ts";

// Development only. No .env, cookies or HTTP redirects, even for this loopback trial.
export async function connectAccount(
  port: number,
  email: string,
  password: string,
) {
  const base =
    "http://127.0.0.1:" +
    z.number().int().min(1024).max(65535).parse(port) +
    "/api/v1/";
  async function request(
    path: string,
    method: string,
    token?: string,
    body?: unknown,
  ) {
    const response = await fetch(base + path, {
      method,
      redirect: "error",
      cache: "no-store",
      signal: AbortSignal.timeout(8000),
      headers: {
        ...(token ? { authorization: "Bearer " + token } : {}),
        ...(body ? { "Content-Type": "application/json" } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (!response.ok) throw new Error("Local request failed");
    return response.json();
  }
  const { user, token } = loginResultSchema.parse(
    await request(
      "native/session",
      "POST",
      undefined,
      loginSchema.parse({ email, password }),
    ),
  );
  return {
    async context(id: string) {
      const state = stateSchema.parse(
        await request(
          "workspaces/" + z.uuid().parse(id) + "/state",
          "GET",
          token,
        ),
      );
      return projectContext(state, id);
    },
    async savePrivateNote(text: string) {
      const expectedActorId = user.id;
      const note = diaryInputSchema.parse({
        action: "create",
        id: randomUUID(),
        body: text,
        expectedActorId,
      });
      const home = personalHomeSchema.parse(
        await request("personal-space", "GET", token),
      );
      const id =
        home.id ??
        personalSpaceResultSchema.parse(
          await request("personal-space", "POST", token, { expectedActorId }),
        ).id;
      const receipt = diaryReceiptSchema.parse(
        await request("workspaces/" + id + "/diary", "POST", token, note),
      );
      if (note.action !== "create" || receipt.id !== note.id)
        throw new Error("Unknown result");
      return receipt;
    },
    async close() {
      await request("native/session", "DELETE", token);
    },
  };
}
export function projectContext(state: z.infer<typeof stateSchema>, id: string) {
  if (state.workspace.id !== id || state.workspace.personal !== false)
    throw new Error("Workspace unavailable");
  const primary = state.goals.find((g) => g.currentPrimary);
  return {
    goal: primary
      ? { content: primary.content, version: primary.version }
      : null,
    decisions: state.commitments
      .filter((c) => c.kind === "decision" && c.status === "effective")
      .map((c) => ({ content: c.content, adoptedAt: c.adoptedAt })),
  };
}
