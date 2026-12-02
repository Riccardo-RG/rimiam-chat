import type { Tx } from "./db.ts";
import { requireThat } from "./errors.ts";
import { changed } from "./workspace-state.ts";

// execute() has already locked this workspace and verified the active member's session.
export async function deleteOwnMessage(
  tx: Tx,
  w: string,
  actor: string,
  messageId: string,
) {
  const values = [w, messageId, actor];
  const own = await tx.query(
    "SELECT 1 FROM message WHERE workspace_id=$1 AND id=$2 AND author_id=$3 AND actor_kind='human' AND purpose='conversation'",
    values,
  );
  requireThat(own.rowCount, "MESSAGE_DELETE_DENIED", 403);
  const event = await tx.query(
    "INSERT INTO message_deletion(workspace_id,message_id,actor_id) VALUES($1,$2,$3) ON CONFLICT DO NOTHING RETURNING message_id",
    values,
  );
  if (event.rowCount) {
    const files =
      "SELECT source_id FROM deleted_message_file WHERE workspace_id=$1 AND message_id=$2";
    await tx.query(
      `INSERT INTO document_visibility_event(workspace_id,source_id,version,withdrawn,actor_id)
       SELECT $1,f.source_id,COALESCE(v.version,0)+1,true,$3 FROM (${files}) f
       LEFT JOIN document_visibility v ON v.workspace_id=$1 AND v.source_id=f.source_id
       WHERE v.withdrawn IS NOT TRUE`,
      values,
    );
    await tx.query(
      `UPDATE document_processing SET status='failed',lease_until=NULL,attempt_id=NULL,error_code='DOCUMENT_WITHDRAWN'
       WHERE workspace_id=$1 AND source_id IN (${files}) AND status IN ('queued','processing')`,
      [w, messageId],
    );
    await tx.query(
      `UPDATE interpretation SET status='stale',lease_until=NULL,error_code='MESSAGE_DELETED'
       WHERE workspace_id=$1 AND (source_id=$2 OR source_id IN (${files})) AND status IN ('queued','running','failed')`,
      [w, messageId],
    );
    await changed(tx, w, "message.delete", true);
  }
  return { messageId, deleted: true };
}
