-- Preserve the private source while removing it from ordinary participant reads.
CREATE TABLE direct_message_deletion (
  chat_id uuid NOT NULL,
  message_id uuid NOT NULL,
  actor_id text NOT NULL,
  deleted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (chat_id, message_id),
  FOREIGN KEY (chat_id, message_id) REFERENCES direct_message(chat_id, id),
  FOREIGN KEY (chat_id, actor_id) REFERENCES direct_reader(chat_id, actor_id)
);
CREATE TRIGGER immutable_direct_message_deletion
BEFORE UPDATE OR DELETE ON direct_message_deletion
FOR EACH ROW EXECUTE FUNCTION reject_historical_mutation();

-- A recap uses every visible message through its last input, including uncited ones.
ALTER TABLE direct_recap ADD COLUMN invalidated_by_message uuid,
  ADD FOREIGN KEY (chat_id, invalidated_by_message)
    REFERENCES direct_message_deletion(chat_id, message_id);
