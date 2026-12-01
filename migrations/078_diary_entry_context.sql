-- Each change retains the whole-notebook setting at that revision. Existing
-- revisions apply to the whole diary; individual selections start empty.
ALTER TABLE diary_link_version
  ADD COLUMN entry_id uuid,
  ADD COLUMN entry_linked boolean,
  ADD CHECK ((entry_id IS NULL) = (entry_linked IS NULL)),
  ADD FOREIGN KEY (workspace_id, entry_id) REFERENCES diary_entry(workspace_id, id);

CREATE INDEX diary_entry_link_history
  ON diary_link_version(workspace_id, entry_id, version DESC)
  WHERE entry_id IS NOT NULL;
