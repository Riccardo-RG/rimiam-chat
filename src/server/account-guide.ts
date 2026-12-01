import { transaction } from "./db.ts";
import { authenticatedSession, eligible } from "./workspace-state.ts";
import { requireThat } from "./errors.ts";

export function accountGuide(
  actor: string,
  session: string,
  change?: { expectedActorId: string },
) {
  return transaction(async (tx) => {
    await authenticatedSession(tx, actor, session);
    await eligible(tx, actor, true);
    if (change) {
      requireThat(
        actor === change.expectedActorId,
        "AUTH_CONTEXT_CHANGED",
        409,
      );
      await tx.query(
        "INSERT INTO account_guide_dismissal(user_id) VALUES ($1) ON CONFLICT DO NOTHING",
        [actor],
      );
      return { actorId: actor, dismissed: true };
    }
    const result = await tx.query(
      "SELECT 1 FROM account_guide_dismissal WHERE user_id=$1",
      [actor],
    );
    return { actorId: actor, dismissed: result.rows.length > 0 };
  });
}
