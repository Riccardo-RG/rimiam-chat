import type { Tx } from "./db.ts";
import { requireThat } from "./errors.ts";
import {
  authenticatedSession,
  changed,
  eligible,
  member,
  type WorkspaceRow,
} from "./workspace-state.ts";

// The caller holds the workspace lock. A retry can only acknowledge this exact act.
export async function deleteWorkspace(
  tx: Tx,
  ws: WorkspaceRow,
  actor: string,
  commandId: string,
  hash: string,
  sessionId?: string,
) {
  const w = ws.id;
  await authenticatedSession(tx, actor, sessionId);
  await eligible(tx, actor, true);
  requireThat(
    !ws.personal_owner_id && ws.created_by === actor,
    "WORKSPACE_ACCESS_DENIED",
    403,
  );
  const prior = await tx.query(
    "SELECT command_id FROM workspace_deletion WHERE workspace_id=$1",
    [w],
  );
  if (prior.rowCount) {
    requireThat(
      prior.rows[0].command_id === commandId,
      "WORKSPACE_ACCESS_DENIED",
      403,
    );
    return { deleted: true };
  }
  await member(tx, w, actor, false, true);
  const used = await tx.query(
    "SELECT 1 FROM command_receipt WHERE workspace_id=$1 AND actor_id=$2 AND command_id=$3",
    [w, actor, commandId],
  );
  requireThat(!used.rowCount, "COMMAND_ID_REUSED");
  await tx.query(
    "INSERT INTO workspace_deletion(workspace_id,actor_id,command_id) VALUES($1,$2,$3)",
    [w, actor, commandId],
  );
  await tx.query(
    `WITH ended AS (
      UPDATE membership SET active=false, version=version+1 WHERE workspace_id=$1 AND active RETURNING *
    ) INSERT INTO membership_history(id,workspace_id,user_id,version,active,actor_id,basis,full_history_accepted,created_at)
      SELECT gen_random_uuid(),workspace_id,user_id,version,false,$2,'workspace.delete',false,clock_timestamp() FROM ended`,
    [w, actor],
  );
  await tx.query(
    `WITH ended AS (
      UPDATE access_relationship SET active=false,version=version+1 WHERE workspace_id=$1 AND active RETURNING *
    ) INSERT INTO access_history(id,workspace_id,relationship_id,version,active,invitations,remove_members,change_access,protected,actor_id,basis)
      SELECT gen_random_uuid(),workspace_id,id,version,false,invitations,remove_members,change_access,protected,$2,'workspace.delete' FROM ended`,
    [w, actor],
  );
  await tx.query(
    "UPDATE invitation SET revoked_at=clock_timestamp() WHERE workspace_id=$1 AND revoked_at IS NULL AND accepted_at IS NULL",
    [w],
  );
  await tx.query(
    "UPDATE workspace_followup SET next_remind_at=NULL WHERE workspace_id=$1 AND next_remind_at IS NOT NULL",
    [w],
  );
  await tx.query(
    "UPDATE interpretation SET status='stale', generation=generation+1, lease_until=NULL WHERE workspace_id=$1 AND status IN ('queued','running')",
    [w],
  );
  await changed(tx, w, "workspace.delete", false, true);
  const result = { deleted: true };
  await tx.query(
    "INSERT INTO command_receipt(workspace_id,actor_id,command_id,request_hash,result) VALUES($1,$2,$3,$4,$5)",
    [w, actor, commandId, hash, JSON.stringify(result)],
  );
  return result;
}
