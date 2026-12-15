-- Navigation only. A diary entry never snapshots the original message.
-- Reads must still verify membership and withdrawal in the source space.
ALTER TABLE diary_entry
  ADD COLUMN source_workspace_id uuid,
  ADD COLUMN source_message_id uuid,
  ADD FOREIGN KEY (source_workspace_id, source_message_id)
    REFERENCES message(workspace_id, id) MATCH FULL;
