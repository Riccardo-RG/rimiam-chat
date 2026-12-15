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
type Note = Omit<DiaryEntry, "individuallyLinked" | "sourceMessage">;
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
  sourceWorkspaceId?: string,
) {
  // The archive binding is immutable. Lock the canonical diary even when
  // two requests arrive through different personal conversations.
  const {
    rows: [workspace],
  } = await tx.query<{ scope: string; personal: boolean }>(
    "SELECT coalesce(personal_archive_id,id) AS scope, personal_owner_id IS NOT NULL AS personal FROM workspace WHERE id=$1",
    [w],
  );
  requireThat(workspace, "WORKSPACE_ACCESS_DENIED", 403);
  const scope = workspace.scope;
  // Match PostgreSQL's canonical UUIDs for both the scope check and lock order.
  const sourceWorkspace = sourceWorkspaceId?.toLowerCase();
  if (sourceWorkspace)
    requireThat(
      scope === sourceWorkspace || workspace.personal,
      "WORKSPACE_ACCESS_DENIED",
      403,
    );
  // Use the same order as other group-to-personal operations.
  for (const id of [...new Set([scope, sourceWorkspace ?? scope])].sort())
    await lockWorkspace(tx, id);
  await member(tx, w, actor, write, true);
  await authenticatedSession(tx, actor, session);
  if (scope !== w) await member(tx, scope, actor, write, true);
  if (sourceWorkspace && sourceWorkspace !== scope)
    await member(tx, sourceWorkspace, actor);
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
    // Keep references out of the model projection. Return neither identifier
    // to the reader after withdrawal, departure or loss of access.
    const { rows } = await tx.query<
      EntryRow & {
        individuallyLinked: boolean;
        hasSource: boolean;
        sourceMessage: DiaryEntry["sourceMessage"];
      }
    >(
      `SELECT ${fields},coalesce((
         SELECT l.entry_linked FROM diary_link_version l
         WHERE (l.workspace_id,l.entry_id)=(d.workspace_id,d.id) ORDER BY l.version DESC LIMIT 1
       ),false) AS "individuallyLinked",
       d.source_message_id IS NOT NULL AS "hasSource",
       CASE WHEN d.source_message_id IS NOT NULL AND EXISTS (
         SELECT 1 FROM visible_message m
         JOIN membership r ON r.workspace_id=m.workspace_id AND r.user_id=$4 AND r.active
         JOIN workspace w ON w.id=m.workspace_id AND w.personal_owner_id IS NULL
         WHERE (m.workspace_id,m.id)=(d.source_workspace_id,d.source_message_id)
           AND (d.workspace_id=m.workspace_id OR d.author_id=$4)
       ) THEN json_build_object('workspaceId',d.source_workspace_id,'messageId',d.source_message_id) END AS "sourceMessage"
       FROM diary_entry d JOIN "user" u ON u.id=d.author_id
       WHERE d.workspace_id=$1 AND ($3::uuid IS NULL OR d.id=$3) AND ($2::uuid IS NULL OR (d.created_at,d.id) <
         (SELECT created_at,id FROM diary_entry WHERE workspace_id=$1 AND id=$2))
       ORDER BY d.created_at DESC,d.id DESC LIMIT 31`,
      [scope, before, entryId, actor],
    );
    return {
      entries: rows
        .slice(0, 30)
        .map(({ hasSource, sourceMessage, ...row }) => ({
          ...entry(row),
          ...(hasSource ? { sourceMessage } : {}),
        })),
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
    const source = "sourceMessage" in input ? input.sourceMessage : undefined;
    const { scope } = await access(
      tx,
      w,
      actor,
      session,
      true,
      source?.workspaceId,
    );
    const state = await linkState(tx, scope);
    if (input.action === "create") {
      const values = [
        scope,
        input.id,
        actor,
        input.body,
        source?.workspaceId ?? null,
        source?.messageId ?? null,
      ];
      // The scoped lock serializes creates. A retry of a committed note only
      // acknowledges its own payload, even if the original was later removed.
      const existing = await tx.query<{ same: boolean }>(
        `SELECT author_id=$3 AND body=$4
          AND source_workspace_id IS NOT DISTINCT FROM $5::uuid
          AND source_message_id IS NOT DISTINCT FROM $6::uuid AS same
         FROM diary_entry WHERE workspace_id=$1 AND id=$2`,
        values,
      );
      if (existing.rowCount) {
        requireThat(existing.rows[0].same, "COMMAND_ID_REUSED", 409);
        return { id: input.id, ...state };
      }
      if ("sourceMessage" in input) {
        requireThat(
          input.expectedVersion === state.version,
          "STATE_STALE",
          409,
        );
        const original = await tx.query(
          `SELECT 1 FROM visible_message m
           JOIN workspace w ON w.id=m.workspace_id AND w.personal_owner_id IS NULL
           WHERE m.workspace_id=$1 AND m.id=$2`,
          [input.sourceMessage.workspaceId, input.sourceMessage.messageId],
        );
        requireThat(original.rowCount, "MESSAGE_NOT_FOUND", 404);
      }
      await tx.query(
        "INSERT INTO diary_entry(workspace_id,id,author_id,body,source_workspace_id,source_message_id) VALUES($1,$2,$3,$4,$5,$6)",
        values,
      );
      await changed(tx, scope, "diary.created", state.linked);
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
