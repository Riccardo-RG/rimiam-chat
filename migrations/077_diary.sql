-- Entries are attributed observations. Linking the diary supplies context to
-- the assistant without changing an entry or adopting it as shared truth.
CREATE TABLE diary_entry (
  workspace_id uuid NOT NULL,
  id uuid NOT NULL,
  author_id text NOT NULL,
  body text NOT NULL CHECK (length(trim(body)) BETWEEN 1 AND 2000),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (workspace_id, id),
  FOREIGN KEY (workspace_id, author_id) REFERENCES membership(workspace_id, user_id)
);
CREATE INDEX diary_chronology ON diary_entry(workspace_id, created_at DESC, id DESC);
CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON diary_entry
  FOR EACH ROW EXECUTE FUNCTION reject_historical_mutation();

CREATE TABLE diary_link_version (
  workspace_id uuid NOT NULL,
  version integer NOT NULL CHECK (version > 0),
  linked boolean NOT NULL,
  changed_by text NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (workspace_id, version),
  FOREIGN KEY (workspace_id, changed_by) REFERENCES membership(workspace_id, user_id)
);
CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON diary_link_version
  FOR EACH ROW EXECUTE FUNCTION reject_historical_mutation();
