import { randomUUID } from "node:crypto";
import { afterAll, expect, it } from "vitest";
import {
  acceptInvitation,
  createWorkspace,
  execute,
} from "../src/server/commands";
import {
  addressedMembers,
  updateReading,
  workspaceDirectory,
} from "../src/server/conversation-reading";
import { pool, transaction } from "../src/server/db";
import { history, messages } from "../src/server/sync";
import { readDocument, requireAvailableDocuments } from "../src/server/sources";
import { snapshot } from "../src/server/queries";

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
  return { id, email, session };
}
type Member = Awaited<ReturnType<typeof person>>;
const cmd = (p: Member, w: string, c: unknown) =>
  execute(p.id, w, randomUUID(), c, p.session);
const send = (p: Member, w: string, content: string, quoteMessageId?: string) =>
  cmd(p, w, { type: "message.send", content, quoteMessageId }).then(
    (r) => r.messageId as string,
  );
async function join(a: Member, b: Member, w: string) {
  const invite = await cmd(a, w, {
    type: "invitation.create",
    email: b.email,
    fullHistoryDisclosed: true,
  });
  await acceptInvitation(b.id, invite.token, true, b.session);
}
it("tracks only actually seen messages, protects admission and prevents a stale tab moving another device's reading point", async () => {
  const a = await person("Ada"),
    b = await person("Beatrice Riva");
  const { id: w } = await createWorkspace(a.id, "Chat", randomUUID());
  const old = await send(a, w, "Prima dell’ingresso");
  await join(a, b, w);
  const mention = await send(a, w, "@Beatrice controlli il testo?"),
    recent = await send(a, w, "È arrivato il file.");
  const { reading } = await snapshot(b.id, w);
  expect(reading.unreadIds).toEqual([mention, recent]);
  const dir = () =>
    transaction((tx) => workspaceDirectory(tx, b.id)).then((entries) =>
      entries.find((e) => e.id === w),
    );
  expect(await dir()).toMatchObject({
    preview: "È arrivato il file.",
    unreadCount: 2,
    mentionCount: 1,
    firstMentionId: mention,
  });
  const read = (
    seen: string[],
    id: string,
    expectedVersion: number,
    atBottom?: boolean,
  ) =>
    updateReading(b.id, b.session, w, {
      admission: reading.admission,
      expectedActorId: b.id,
      seen,
      anchor: { id, offset: atBottom ? 0 : 14, atBottom, expectedVersion },
    });
  await read([recent], recent, 0, true);
  await read([], old, 0);
  expect((await snapshot(b.id, w)).reading).toMatchObject({
    anchorId: recent,
    anchorAtBottom: true,
    cursorVersion: 1,
    unreadIds: [mention],
    mentionIds: [mention],
  });
  const other = await createWorkspace(a.id, "Altra", randomUUID()),
    foreign = await send(a, other.id, "Privato dello spazio");
  await expect(read([mention, foreign], recent, 1)).rejects.toThrow(
    "MESSAGE_NOT_FOUND",
  );
  expect((await dir())?.mentionCount).toBe(1);
  await read([mention], mention, 1);
  expect((await snapshot(b.id, w)).reading.anchorAtBottom).toBe(false);
  expect((await dir())?.unreadCount).toBe(0);
  await cmd(b, w, { type: "member.leave", confirmed: true });
  await join(a, b, w);
  expect((await snapshot(b.id, w)).reading).toMatchObject({
    anchorId: null,
    anchorAtBottom: false,
    cursorVersion: 0,
  });
  await expect(read([], old, 2)).rejects.toThrow("READING_ADMISSION_CHANGED");
});
it("closes only the explicitly addressed person's alert on a quoted answer or a personal acknowledgement", async () => {
  const a = await person("Ada"),
    b = await person("Matteo"),
    c = await person("Giulia");
  const { id: w } = await createWorkspace(a.id, "Riscontri", randomUUID());
  await join(a, b, w);
  await join(a, c, w);
  const question = await send(a, w, "Approfondiamo la prova?");
  await cmd(a, w, {
    type: "conversation.requestAnswer",
    messageId: question,
    recipients: [b.id, c.id],
  });
  await send(b, w, "Altro argomento");
  expect((await snapshot(b.id, w)).reading.requestIds).toEqual([question]);
  const reply = await send(b, w, "Sì, per venerdì.", question);
  const after = await snapshot(b.id, w);
  expect(after.messages.find((m) => m.id === reply)?.quoteMessageId).toBe(
    question,
  );
  expect(after.reading.requestIds).toEqual([]);
  expect((await snapshot(c.id, w)).reading.requestIds).toEqual([question]);
  await cmd(c, w, { type: "conversation.answered", messageId: question });
  expect((await snapshot(c.id, w)).reading.requestIds).toEqual([]);
  expect(after.commitments).toEqual([]);
});
it("does not turn an email address or an ambiguous given name into a personal mention", () => {
  const people = [
    { id: "a", name: "Mara Rossi" },
    { id: "b", name: "Mara Tosi" },
  ];
  expect(addressedMembers("a@Mara @Mara @Emme", people)).toEqual([]);
  expect(addressedMembers("@Mara Rossi, controlli?", people)).toEqual(["a"]);
  expect(addressedMembers("@Mara", people, ["b"])).toEqual(["b"]);
});

it("withdraws only the author's ordinary group publication for both readers while preserving source identity and independent replies", async () => {
  const owner = await person("Owner"),
    author = await person("Author");
  const { id: w } = await createWorkspace(owner.id, "Foto", randomUUID());
  await join(owner, author, w);
  const text = "Private wording before withdrawal";
  const sent = await cmd(author, w, {
    type: "message.send",
    content: text,
    attachments: [
      {
        filename: "appunti.txt",
        bytesBase64: Buffer.from("Original attachment").toString("base64"),
      },
    ],
  });
  const messageId = sent.messageId as string;
  const source = (await snapshot(owner.id, w)).sources.find(
    (s) => s.shared_message_id === messageId,
  )!;
  const reply = await send(owner, w, "Independent reply", messageId);
  const remove = { type: "message.delete", messageId, confirmed: true };
  await expect(cmd(owner, w, remove)).rejects.toMatchObject({
    code: "MESSAGE_DELETE_DENIED",
  });
  await expect(
    cmd(author, w, { ...remove, confirmed: false }),
  ).rejects.toThrow();
  await expect(
    execute(author.id, w, randomUUID(), remove),
  ).rejects.toMatchObject({ code: "AUTHENTICATED_SESSION_REQUIRED" });
  await expect(
    cmd(
      author,
      (await createWorkspace(author.id, "Other", randomUUID())).id,
      remove,
    ),
  ).rejects.toMatchObject({ code: "MESSAGE_DELETE_DENIED" });
  const receipt = randomUUID();
  await Promise.all([
    execute(author.id, w, receipt, remove, author.session),
    cmd(author, w, remove),
  ]);
  expect(await execute(author.id, w, receipt, remove, author.session)).toEqual({
    messageId,
    deleted: true,
  });
  for (const member of [owner, author]) {
    const snapshotAfter = await snapshot(member.id, w);
    const rows = snapshotAfter.messages;
    expect(rows.find((m) => m.id === messageId)).toMatchObject({
      deleted: true,
      content: "",
      reference: null,
    });
    expect(rows.find((m) => m.id === reply)).toMatchObject({
      content: "Independent reply",
      quoteMessageId: messageId,
      quoteDeleted: true,
    });
    expect(snapshotAfter.sources.some((s) => s.id === source.id)).toBe(false);
    expect(snapshotAfter.reading.unreadIds).not.toContain(messageId);
    for (const result of [
      await history(member.id, w, 100, 99, 10),
      await messages(member.id, w, 0, 99, 10),
    ]) {
      expect(result.messages.find((m) => m.id === messageId)).toMatchObject({
        deleted: true,
        content: "",
      });
      expect(result.messages.find((m) => m.id === reply)).toMatchObject({
        quoteDeleted: true,
        quoteMessageId: messageId,
      });
    }
    await expect(readDocument(member.id, w, source.id)).rejects.toMatchObject({
      code: "SOURCE_NOT_FOUND",
    });
  }
  await expect(send(owner, w, "New quote", messageId)).rejects.toMatchObject({
    code: "MESSAGE_NOT_FOUND",
  });
  await expect(
    cmd(author, w, {
      type: "document.restore",
      sourceId: source.id,
      documentVersion: 1,
      expectedVisibilityVersion: 2,
    }),
  ).rejects.toMatchObject({ code: "DOCUMENT_VISIBILITY_DENIED" });
  await expect(
    transaction((tx) => requireAvailableDocuments(tx, w, [messageId])),
  ).rejects.toMatchObject({ code: "MESSAGE_DELETED" });
  expect(
    (
      await pool.query(
        "SELECT content FROM message WHERE workspace_id=$1 AND id=$2",
        [w, messageId],
      )
    ).rows[0].content,
  ).toBe(text);
  expect(
    (
      await pool.query(
        "SELECT count(*)::int AS n FROM workspace_change WHERE workspace_id=$1 AND kind='message.delete'",
        [w],
      )
    ).rows[0].n,
  ).toBe(1);
  await cmd(owner, w, { ...remove, messageId: reply });
  const directory = await transaction((tx) =>
    workspaceDirectory(tx, author.id),
  );
  expect(directory.find((s) => s.id === w)).toMatchObject({
    preview: null,
    previewDeleted: true,
  });
});
