import { randomUUID } from "node:crypto";
import { afterAll, expect, it } from "vitest";
import { pool } from "../src/server/db";
import {
  acceptInvitation,
  createWorkspace,
  execute,
  openPersonalSpace,
} from "../src/server/commands";
import { diaryPage, writeDiary } from "../src/server/diary";
import { personalChatAct } from "../src/server/personal-chats";
import {
  claimInterpretation,
  publishInterpretation,
} from "../src/server/interpretation";
import { workspaceConsultation } from "../src/server/private-consultation";
import type { StructuredModel } from "../src/server/structured-llm";

afterAll(() => pool.end());
async function account() {
  const id = randomUUID(),
    session = randomUUID(),
    email = id + "@example.test";
  await pool.query(
    'INSERT INTO "user"(id,name,email,"emailVerified","createdAt","updatedAt",eligible) VALUES($1,$1,$2,true,now(),now(),true)',
    [id, email],
  );
  await pool.query(
    `INSERT INTO session(id,token,"userId","expiresAt","createdAt","updatedAt") VALUES($1,$2,$3,now()+interval '1 day',now(),now())`,
    [session, randomUUID(), id],
  );
  return { id, session, email };
}
type Account = Awaited<ReturnType<typeof account>>;
const save = (a: Account, w: string, body: string, id = randomUUID()) =>
  writeDiary(a.id, a.session, w, { action: "create", body, id });
const link = (
  a: Account,
  w: string,
  linked: boolean,
  expectedVersion: number,
) =>
  writeDiary(a.id, a.session, w, { action: "link", expectedVersion, linked });
const page = (a: Account, w: string, before: string | null = null) =>
  diaryPage(a.id, a.session, w, before);
async function turn(a: Account, w: string) {
  const msg = await execute(
    a.id,
    w,
    randomUUID(),
    {
      type: "message.send",
      content: "@Emme cosa dice il diario sul preventivo?",
    },
    a.session,
  );
  const claim = await claimInterpretation(msg.interpretationId);
  expect(claim).toBeTruthy();
  return claim!;
}
const observe = { needsMore: [], proposals: [] };

it("keeps entries in chronological pages, makes retries safe, and enforces membership, identity and write access", async () => {
  const a = await account(),
    b = await account();
  const { id: w } = await createWorkspace(a.id, "Diario", randomUUID());
  const id = randomUUID();
  expect(await page(a, w)).toMatchObject({
    entries: [],
    linked: false,
    version: 0,
    canWrite: true,
  });
  const [original, retry] = await Promise.all([
    save(a, w, "Prima nota", id),
    save(a, w, "Prima nota", id),
  ]);
  expect(original).toEqual(retry);
  await expect(save(a, w, "Altro", id)).rejects.toThrow("COMMAND_ID_REUSED");
  for (let n = 1; n <= 30; n++) await save(a, w, "Nota " + n);
  const first = await page(a, w),
    second = await page(a, w, first.next);
  expect(first.entries).toHaveLength(30);
  expect(first.entries[0].body).toBe("Nota 30");
  expect(second).toMatchObject({
    entries: [{ id, authorId: a.id, body: "Prima nota" }],
    next: null,
  });
  const add = await execute(
    a.id,
    w,
    randomUUID(),
    { type: "invitation.create", email: b.email, fullHistoryDisclosed: true },
    a.session,
  );
  await expect(page(b, w)).rejects.toThrow("WORKSPACE_ACCESS_DENIED");
  await acceptInvitation(b.id, add.token, true, b.session);
  expect((await page(b, w)).entries).toEqual(first.entries);
  await link(b, w, true, 0);
  expect((await link(b, w, true, 0)).version).toBe(1);
  await link(a, w, false, 1);
  await expect(link(b, w, true, 0)).rejects.toThrow("STATE_STALE");
  await pool.query(
    "UPDATE membership SET contributes=false WHERE workspace_id=$1 AND user_id=$2",
    [w, b.id],
  );
  expect((await page(b, w)).canWrite).toBe(false);
  await expect(save(b, w, "No")).rejects.toThrow("WORKSPACE_ACCESS_DENIED");
  await expect(link(b, w, true, 2)).rejects.toThrow("WORKSPACE_ACCESS_DENIED");
  await expect(
    writeDiary(b.id, a.session, w, {
      action: "create",
      id: randomUUID(),
      body: "No",
    }),
  ).rejects.toThrow();
});

it("shares one personal notebook across the account's chats and fences unlinking before an in-flight answer is published", async () => {
  const a = await account(),
    b = await account(),
    t = randomUUID();
  const archive = (await openPersonalSpace(a.id, a.session)).id;
  await personalChatAct(a.id, a.session, {
    action: "new",
    thread: t,
    expectedActorId: a.id,
  });
  const { id: w } = await createWorkspace(
    a.id,
    "Gruppo separato",
    randomUUID(),
  );
  await save(a, t, "Riservato al titolare");
  await save(a, w, "Nota del gruppo");
  expect((await page(a, archive)).entries.map((e) => e.body)).toEqual([
    "Riservato al titolare",
  ]);
  await expect(page(b, t)).rejects.toThrow("WORKSPACE_ACCESS_DENIED");
  const off = await turn(a, t);
  expect(off.context.diaryNotes).toBeUndefined();
  await publishInterpretation(off, observe);
  await link(a, archive, true, 0);
  const enabled = await turn(a, t);
  expect(enabled.context.diaryNotes?.map((e) => e.body)).toEqual([
    "Riservato al titolare",
  ]);
  await link(a, w, true, 0);
  const group = await turn(a, w);
  expect(group.context.diaryNotes?.map((e) => e.body)).toEqual([
    "Nota del gruppo",
  ]);
  await link(a, t, false, 1);
  expect(await publishInterpretation(enabled, observe)).toBe(false);
  expect((await turn(a, t)).context.diaryNotes).toBeUndefined();
  expect((await page(a, archive)).entries).toHaveLength(1);
});

it("consults only linked notes in the selected group, returns dated attribution and rejects an in-flight disclosure after unlink", async () => {
  const a = await account();
  const { id: w } = await createWorkspace(a.id, "Contesto", randomUUID());
  const archive = (await openPersonalSpace(a.id, a.session)).id;
  await save(a, archive, "Promemoria strettamente personale");
  await link(a, archive, true, 0);
  const note = await save(a, w, "Preventivo approvabile venerdì");
  const ask = (model: StructuredModel) =>
    workspaceConsultation(
      a.id,
      a.session,
      w,
      {
        action: "ask",
        id: randomUUID(),
        expectedActorId: a.id,
        kind: "context",
        question: "Cosa indica il diario sul preventivo?",
      },
      model,
    );
  const check = (visible: boolean, interrupt = false): StructuredModel => ({
    async generateJSON({ schema, prompt }) {
      expect(prompt).not.toContain("Promemoria strettamente personale");
      const notes = JSON.parse(prompt).evidence.filter(
        (e: { kind: string }) => e.kind === "diary_entry",
      );
      expect(notes).toHaveLength(visible ? 1 : 0);
      if (visible)
        expect(notes[0]).toMatchObject({
          id: note.id,
          content: "Preventivo approvabile venerdì",
          provenance: { authorId: a.id, authorName: a.id },
        });
      if (interrupt) await link(a, w, false, 1);
      return schema.parse({
        answer: "Lettura privata.",
        keys: notes.map((e: { key: string }) => e.key),
        moreTerms: [],
      });
    },
  });
  await ask(check(false));
  await link(a, w, true, 0);
  expect((await ask(check(true))).references).toMatchObject([
    {
      kind: "diary_entry",
      id: note.id,
      version: 1,
      label: "Preventivo approvabile venerdì",
    },
  ]);
  await expect(ask(check(true, true))).rejects.toThrow("DIARY_LINK_CHANGED");
  await ask(check(false));
});
