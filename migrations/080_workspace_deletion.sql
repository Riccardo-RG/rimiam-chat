-- An explicit deletion ends access for the entire group and retains its sources.
CREATE TABLE workspace_deletion (
  workspace_id uuid PRIMARY KEY REFERENCES workspace(id),
  actor_id text NOT NULL REFERENCES "user"(id),
  command_id uuid NOT NULL,
  deleted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (workspace_id,actor_id,command_id)
    REFERENCES command_receipt(workspace_id,actor_id,command_id) DEFERRABLE INITIALLY DEFERRED
);
CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON workspace_deletion
  FOR EACH ROW EXECUTE FUNCTION reject_historical_mutation();
