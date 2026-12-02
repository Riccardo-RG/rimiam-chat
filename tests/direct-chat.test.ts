import { randomUUID } from "node:crypto";
import { afterAll, expect, it, vi } from "vitest";
import { pool } from "../src/server/db";
import {
  createWorkspace,
  execute,
  acceptInvitation,
} from "../src/server/commands";
import {
  openDirect,
  directCommand,
  directDirectory,
  directView,
  directFile,
} from "../src/server/direct-chat";
import { directInputSchema } from "../src/contracts/direct-chat";
import type { StructuredModel } from "../src/server/structured-llm";
afterAll(() => pool.end());
async function person(name: string) {
  const id = randomUUID(),
    session = randomUUID(),
    email = id + "@example.test";
  await pool.query(
    'INSERT INTO "user"(id,name,email,"emailVerified","createdAt","updatedAt",eligible) VALUES($1,$2,$3,true,now(),now(),true)',
    [id, name, email],
  );
  await pool.query(
    `INSERT INTO session(id,token,"userId","expiresAt","createdAt","updatedAt") VALUES($1,$2,$3,now()+interval '1 day',now(),now())`,
    [session, randomUUID(), id],
  );
  return { id, session, email };
}
type Person = Awaited<ReturnType<typeof person>>;
async function setup() {
  const a = await person("Ada"),
    b = await person("Bea"),
    foreign = await person("Carlo");
  const { id: w } = await createWorkspace(a.id, "Gruppo", randomUUID());
  const i = await execute(
    a.id,
    w,
    randomUUID(),
    { type: "invitation.create", email: b.email, fullHistoryDisclosed: true },
    a.session,
  );
  await acceptInvitation(b.id, i.token, true, b.session);
  const [{ id }, same] = await Promise.all([
    openDirect(a.id, a.session, b.id),
    openDirect(b.id, b.session, a.id),
  ]);
  expect(same.id).toBe(id);
  const cmd = (p: Person, c: object, model?: StructuredModel) =>
    directCommand(
      p.id,
      p.session,
      id,
      directInputSchema.parse({ expectedActorId: p.id, ...c }),
      model,
    );
  return { a, b, foreign, id, w, cmd };
}
it("isolates messages and attachments, requires actual contacts, supports retry and never dispatches implicit AI operations", async () => {
  const { a, b, foreign, id, w, cmd } = await setup();
  await expect(openDirect(a.id, a.session, foreign.id)).rejects.toThrow(
    "PERSONAL_CONTACT_UNAVAILABLE",
  );
  expect(await directDirectory(b.id, b.session)).toEqual([]);
  const sent = randomUUID(),
    payload = {
      type: "send",
      id: sent,
      text: "@Emme /ricerca dimmi qualcosa",
      attachments: [
        {
          filename: "note.txt",
          bytesBase64: Buffer.from("Confidenziale").toString("base64"),
        },
      ],
    };
  await cmd(a, payload);
  await cmd(a, payload);
  await expect(cmd(a, { ...payload, text: "Diverso" })).rejects.toThrow(
    "COMMAND_ID_REUSED",
  );
  expect((await directDirectory(b.id, b.session))[0]).toMatchObject({
    id,
    name: "Ada",
    unreadCount: 1,
  });
  const view = await directView(b.id, b.session, id);
  expect(view.messages).toHaveLength(1);
  const file = view.messages[0].files[0];
  expect(
    (await directFile(b.id, b.session, id, file.id)).original_bytes.toString(),
  ).toBe("Confidenziale");
  await expect(directView(foreign.id, foreign.session, id)).rejects.toThrow(
    "DIRECT_CHAT_NOT_FOUND",
  );
  await expect(
    directFile(foreign.id, foreign.session, id, file.id),
  ).rejects.toThrow("DIRECT_CHAT_NOT_FOUND");
  expect(
    (
      await pool.query("SELECT FROM message WHERE workspace_id=$1 AND id=$2", [
        w,
        sent,
      ])
    ).rowCount,
  ).toBe(0);
  await cmd(b, {
    type: "read",
    seen: [sent],
    anchor: { id: sent, expectedVersion: 0, offset: 0, atBottom: true },
  });
  await cmd(b, {
    type: "read",
    seen: [],
    anchor: { id: sent, expectedVersion: 0, offset: 8 },
  });
  expect((await directView(b.id, b.session, id)).reading).toMatchObject({
    anchorId: sent,
    anchorAtBottom: true,
    cursorVersion: 1,
  });
  expect((await directView(a.id, a.session, id)).reading.anchorAtBottom).toBe(
    false,
  );
  expect((await directDirectory(b.id, b.session))[0].unreadCount).toBe(0);
  expect(
    directInputSchema.safeParse({
      ...payload,
      expectedActorId: a.id,
      attachments: [{ ...payload.attachments[0], allowModelProcessing: true }],
    }).success,
  ).toBe(false);
});
it("validates bilateral consent through dispatch and delivery; recaps remain private when consent is withdrawn", async () => {
  const { a, b, id, cmd } = await setup(),
    sent = randomUUID();
  await cmd(a, { type: "send", id: sent, text: "Proviamo venerdì." });
  const model = {
    generateJSON: vi.fn(async () => ({
      text: "Si parla di venerdì.",
      sourceIds: [sent],
    })),
  } as unknown as StructuredModel;
  const consent = (p: Person, v: number, on: boolean) =>
    cmd(p, {
      type: "consent",
      expectedVersion: v,
      enabled: on,
      id: randomUUID(),
    });
  const recap = (p: Person, m = model) =>
    cmd(p, { type: "recap", id: randomUUID() }, m);
  await consent(a, 0, true);
  await expect(recap(a)).rejects.toThrow("DIRECT_RECAP_CONSENT_REQUIRED");
  expect(model.generateJSON).not.toHaveBeenCalled();
  await consent(b, 0, true);
  await recap(a);
  expect((await directView(a.id, a.session, id)).recaps).toHaveLength(1);
  expect((await directView(b.id, b.session, id)).recaps).toEqual([]);
  const ungrounded = {
    generateJSON: async () => ({
      text: "Una conclusione senza fonte.",
      sourceIds: [randomUUID()],
    }),
  } as unknown as StructuredModel;
  await expect(recap(a, ungrounded)).rejects.toThrow("AI_OUTPUT_PARSE_ERROR");
  expect((await directView(a.id, a.session, id)).recaps).toHaveLength(1);
  const revoke = {
    generateJSON: vi.fn(async () => {
      await consent(b, 2, false);
      return { text: "Tardi", sourceIds: [sent] };
    }),
  } as unknown as StructuredModel;
  await expect(recap(a, revoke)).rejects.toThrow("DIRECT_CONSENT_STALE");
  await expect(recap(a)).rejects.toThrow("DIRECT_RECAP_CONSENT_REQUIRED");
  expect((await directView(a.id, a.session, id)).recaps).toHaveLength(1);
});

it("removes a sender's message for both participants, fencing quotes, bytes, unread counts and retries", async () => {
  const { a, b, foreign, id, cmd } = await setup();
  const messageId = randomUUID();
  const payload = {
    type: "send",
    id: messageId,
    text: "Versione riservata",
    attachments: [
      {
        filename: "piano.txt",
        bytesBase64: Buffer.from("Budget originale").toString("base64"),
      },
    ],
  };
  await cmd(a, payload);
  const before = (await directView(b.id, b.session, id)).messages[0];
  const fileId = before.files[0].id;
  const deletion = { type: "delete", messageId, confirmed: true };
  expect(
    directInputSchema.safeParse({
      ...deletion,
      expectedActorId: a.id,
      confirmed: false,
    }).success,
  ).toBe(false);
  expect(
    directInputSchema.safeParse({
      type: "delete",
      messageId,
      expectedActorId: a.id,
    }).success,
  ).toBe(false);
  await expect(cmd(a, { ...deletion, expectedActorId: b.id })).rejects.toThrow(
    "AUTH_CONTEXT_CHANGED",
  );
  await expect(cmd(b, deletion)).rejects.toThrow("MESSAGE_DELETE_DENIED");
  await expect(cmd(foreign, deletion)).rejects.toThrow("DIRECT_CHAT_NOT_FOUND");
  await expect(
    cmd(a, { ...deletion, messageId: randomUUID() }),
  ).rejects.toThrow("MESSAGE_NOT_FOUND");
  const replyId = randomUUID();
  await cmd(b, {
    type: "send",
    id: replyId,
    text: "Preso in carico",
    quoteId: messageId,
  });
  const otherMessage = randomUUID();
  await cmd(a, { type: "send", id: otherMessage, text: "Messaggio eliminato" });
  expect((await directDirectory(b.id, b.session))[0]).toMatchObject({
    preview: "Messaggio eliminato",
    previewDeleted: false,
    unreadCount: 2,
  });
  await cmd(a, { ...deletion, messageId: otherMessage });
  const receipts = await Promise.all([
    cmd(a, deletion),
    cmd(a, deletion),
    cmd(a, payload),
  ]);
  expect(receipts).toEqual(Array(3).fill({ messageId }));
  for (const p of [a, b]) {
    const view = await directView(p.id, p.session, id);
    expect(view.messages[0]).toMatchObject({
      id: messageId,
      authorId: a.id,
      sentAt: before.sentAt,
      text: "",
      files: [],
      quoteId: null,
      deleted: true,
    });
    expect(view.messages[1]).toMatchObject({
      id: replyId,
      text: "Preso in carico",
      quoteId: messageId,
      quoteDeleted: true,
    });
    expect(view.reading.unreadIds).not.toContain(messageId);
    expect((await directDirectory(p.id, p.session))[0]).toMatchObject({
      previewDeleted: true,
      preview: "Messaggio eliminato",
    });
    await expect(directFile(p.id, p.session, id, fileId)).rejects.toThrow(
      "FILE_NOT_FOUND",
    );
    await expect(
      cmd(p, {
        type: "send",
        id: randomUUID(),
        text: "Nuova citazione",
        quoteId: messageId,
      }),
    ).rejects.toThrow("MESSAGE_NOT_FOUND");
  }
  expect((await directDirectory(b.id, b.session))[0].unreadCount).toBe(0);
  const { rows: sources } = await pool.query(
    `SELECT m.body,f.original_bytes,d.actor_id FROM direct_message m
      JOIN direct_file f ON f.chat_id=m.chat_id AND f.message_id=m.id
      JOIN direct_message_deletion d ON d.chat_id=m.chat_id AND d.message_id=m.id
      WHERE m.id=$1`,
    [messageId],
  );
  expect(sources).toEqual([
    {
      body: payload.text,
      original_bytes: Buffer.from("Budget originale"),
      actor_id: a.id,
    },
  ]);
});

it("fences prior and in-flight recaps even for uncited inputs, and excludes deleted sources from new requests", async () => {
  const { a, b, id, cmd } = await setup();
  for (const p of [a, b])
    await cmd(p, {
      type: "consent",
      expectedVersion: 0,
      enabled: true,
      id: randomUUID(),
    });
  const removed = randomUUID(),
    kept = randomUUID();
  await cmd(a, {
    type: "send",
    id: removed,
    text: "Budget iniziale segreto",
    attachments: [
      {
        filename: "privato.txt",
        bytesBase64: Buffer.from("Note").toString("base64"),
      },
    ],
  });
  await cmd(b, { type: "send", id: kept, text: "La revisione è venerdì." });
  const makeRecap = (p: Person, recapId: string, model: StructuredModel) =>
    cmd(p, { type: "recap", id: recapId }, model);
  const output = {
    text: "La revisione del budget iniziale segreto è venerdì.",
    sourceIds: [kept],
  };
  const early = randomUUID();
  const oldModel = {
    generateJSON: async () => output,
  } as unknown as StructuredModel;
  await makeRecap(a, early, oldModel);
  await makeRecap(b, randomUUID(), oldModel);
  const deletion = { type: "delete", messageId: removed, confirmed: true };
  const racingModel = {
    generateJSON: async () => {
      await cmd(a, deletion);
      return output;
    },
  } as unknown as StructuredModel;
  await expect(makeRecap(a, randomUUID(), racingModel)).rejects.toThrow(
    "DIRECT_RECAP_STALE",
  );
  for (const p of [a, b])
    expect((await directView(p.id, p.session, id)).recaps).toHaveLength(0);
  await expect(makeRecap(a, early, oldModel)).rejects.toThrow(
    "DIRECT_RECAP_STALE",
  );
  const cleanModel = {
    generateJSON: vi.fn(async ({ prompt }: { prompt: string }) => {
      expect(prompt).not.toMatch(/segreto|privato\.txt/);
      expect(prompt).not.toContain(removed);
      expect(prompt).toContain(kept);
      return { text: "La revisione è venerdì.", sourceIds: [kept] };
    }),
  } as unknown as StructuredModel;
  const clean = randomUUID();
  await makeRecap(a, clean, cleanModel);
  await cmd(a, deletion);
  expect(
    (await directView(a.id, a.session, id)).recaps.map((r) => r.id),
  ).toEqual([clean]);
  await cmd(b, { ...deletion, messageId: kept });
  await expect(makeRecap(a, randomUUID(), cleanModel)).rejects.toThrow(
    "NO_MESSAGES_TO_SUMMARIZE",
  );
  expect(cleanModel.generateJSON).toHaveBeenCalledTimes(1);
});
