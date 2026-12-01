import type { DiaryEntry, DiaryInput } from "../contracts/diary.ts";
import { transaction, type Tx } from "./db.ts";
import { requireThat } from "./errors.ts";
import {
  authenticatedSession,
  changed,
  lockWorkspace,
  member,
} from "./workspace-state.ts";

type LinkState = { linked: boolean; version: number };
type Note = Omit<DiaryEntry, "individuallyLinked">;
export type DiarySelection = {
  scope: string;
  version: number;
  entries: Note[];
};

async function linkState(tx: Tx, scope: string): Promise<LinkState> {
  return (
    (
      await tx.query<LinkState>(
        "SELECT version, linked FROM diary_link_version WHERE workspace_id=$1 ORDER BY version DESC LIMIT 1",
        [scope],
      )
    ).rows[0] ?? { version: 0, linked: false }
  );
}

// Additional private conversations share their owner's notebook, not the
// conversation histories. Direct chats have no workspace to resolve here.
async function access(
  tx: Tx,
  w: string,
  actor: string,
  session: string,
  write = false,
) {
  // The archive binding is immutable. Lock the canonical diary even when
  // two requests arrive through different personal conversations.
  const {
    rows: [workspace],
  } = await tx.query<{ scope: string }>(
    "SELECT coalesce(personal_archive_id,id) AS scope FROM workspace WHERE id=$1",
    [w],
  );
  requireThat(workspace, "WORKSPACE_ACCESS_DENIED", 403);
  const scope = workspace.scope;
  await lockWorkspace(tx, scope);
  await member(tx, w, actor, write, true);
  await authenticatedSession(tx, actor, session);
  if (scope !== w) await member(tx, scope, actor, write, true);
  const {
    rows: [membership],
  } = await tx.query<{ contributes: boolean }>(
    "SELECT contributes FROM membership WHERE workspace_id=$1 AND user_id=$2 AND active",
    [scope, actor],
  );
  return { scope, canWrite: membership.contributes };
}

const fields =
  'd.id,d.author_id AS "authorId",u.name AS "authorName",d.body,d.created_at AS "createdAt"';
type EntryRow = Omit<Note, "createdAt"> & { createdAt: Date };
function entry<T extends EntryRow>({ createdAt, ...fields }: T) {
  return { ...fields, createdAt: createdAt.toISOString() };
}

export function diaryPage(
  actor: string,
  session: string,
  w: string,
  before: string | null,
  entryId: string | null = null,
) {
  return transaction(async (tx) => {
    const { scope, canWrite } = await access(tx, w, actor, session);
    const { rows } = await tx.query<EntryRow & { individuallyLinked: boolean }>(
      `SELECT ${fields},coalesce((
         SELECT l.entry_linked FROM diary_link_version l
         WHERE (l.workspace_id,l.entry_id)=(d.workspace_id,d.id) ORDER BY l.version DESC LIMIT 1
       ),false) AS "individuallyLinked"
       FROM diary_entry d JOIN "user" u ON u.id=d.author_id
       WHERE d.workspace_id=$1 AND ($3::uuid IS NULL OR d.id=$3) AND ($2::uuid IS NULL OR (d.created_at,d.id) <
         (SELECT created_at,id FROM diary_entry WHERE workspace_id=$1 AND id=$2))
       ORDER BY d.created_at DESC,d.id DESC LIMIT 31`,
      [scope, before, entryId],
    );
    return {
      entries: rows.slice(0, 30).map(entry),
      next: rows.length > 30 ? rows[29].id : null,
      canWrite,
      ...(await linkState(tx, scope)),
    };
  });
}

export function writeDiary(
  actor: string,
  session: string,
  w: string,
  input: DiaryInput,
) {
  return transaction(async (tx) => {
    const { scope } = await access(tx, w, actor, session, true);
    const state = await linkState(tx, scope);
    if (input.action === "create") {
      const inserted = await tx.query(
        "INSERT INTO diary_entry(workspace_id,id,author_id,body) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
        [scope, input.id, actor, input.body],
      );
      if (!inserted.rowCount) {
        const same = await tx.query(
          "SELECT 1 FROM diary_entry WHERE workspace_id=$1 AND id=$2 AND author_id=$3 AND body=$4",
          [scope, input.id, actor, input.body],
        );
        requireThat(same.rowCount, "COMMAND_ID_REUSED", 409);
      } else await changed(tx, scope, "diary.created", state.linked);
      return { id: input.id, ...state };
    }
    const entryId = input.action === "link_entry" ? input.id : null;
    let current = state.linked;
    if (entryId) {
      const { rows } = await tx.query<{ selected: boolean }>(
        `SELECT coalesce((
           SELECT l.entry_linked FROM diary_link_version l
           WHERE (l.workspace_id,l.entry_id)=(d.workspace_id,d.id) ORDER BY l.version DESC LIMIT 1
         ),false) AS selected FROM diary_entry d WHERE d.workspace_id=$1 AND d.id=$2`,
        [scope, entryId],
      );
      requireThat(rows[0], "DIARY_ENTRY_NOT_FOUND", 404);
      current = rows[0].selected;
    }
    if (state.version !== input.expectedVersion) {
      // Only a retry of the latest change to the same target may reuse its acknowledgement.
      requireThat(
        state.version === input.expectedVersion + 1 &&
          current === input.linked &&
          (
            await tx.query(
              "SELECT 1 FROM diary_link_version WHERE workspace_id=$1 AND version=$2 AND entry_id IS NOT DISTINCT FROM $3::uuid",
              [scope, state.version, entryId],
            )
          ).rowCount,
        "STATE_STALE",
        409,
      );
    } else if (current !== input.linked) {
      state.version++;
      if (!entryId) state.linked = input.linked;
      await tx.query(
        "INSERT INTO diary_link_version(workspace_id,version,linked,changed_by,entry_id,entry_linked) VALUES($1,$2,$3,$4,$5,$6)",
        [
          scope,
          state.version,
          state.linked,
          actor,
          entryId,
          entryId ? input.linked : null,
        ],
      );
      await changed(tx, scope, "diary.link_changed", true);
    }
    return { id: entryId ?? scope, ...state };
  });
}

// Limit the candidate set before ranking, including on expanded model requests.
export async function selectDiaryContext(
  tx: Tx,
  scope: string,
  terms: string[],
): Promise<DiarySelection> {
  const state = await linkState(tx, scope);
  if (!state.version) return { scope, version: 0, entries: [] };
  const selectedOnly = state.linked
    ? ""
    : `JOIN (
      SELECT DISTINCT ON (entry_id) entry_id,entry_linked FROM diary_link_version
      WHERE workspace_id=$1 AND entry_id IS NOT NULL ORDER BY entry_id,version DESC
    ) l ON l.entry_id=d.id AND l.entry_linked`;
  const { rows } = await tx.query<EntryRow>(
    `SELECT ${fields} FROM diary_entry d JOIN "user" u ON u.id=d.author_id
     ${selectedOnly}
     WHERE d.workspace_id=$1 ORDER BY
       (SELECT count(*) FROM unnest($2::text[]) term WHERE strpos(lower(d.body),lower(term))>0 OR d.id::text=term) DESC,
       d.created_at DESC,d.id DESC LIMIT 6`,
    [scope, terms.slice(0, 12)],
  );
  return { scope, version: state.version, entries: rows.map(entry) };
}

export async function diarySelectionCurrent(
  tx: Tx,
  selection: DiarySelection | undefined,
) {
  if (!selection?.entries.length) return true;
  // Link changes and publication preflights both lock this canonical workspace.
  await tx.query("SELECT id FROM workspace WHERE id=$1 FOR SHARE", [
    selection.scope,
  ]);
  const state = await linkState(tx, selection.scope);
  return state.version === selection.version;
}
