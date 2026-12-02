-- Keep the source identity and timeline position while withdrawing the publication.
CREATE TABLE message_deletion (
 workspace_id uuid NOT NULL, message_id uuid NOT NULL, actor_id text NOT NULL REFERENCES "user"(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(workspace_id,message_id),
 FOREIGN KEY(workspace_id,message_id) REFERENCES message(workspace_id,id)
);
CREATE TRIGGER immutable_record BEFORE UPDATE OR DELETE ON message_deletion
 FOR EACH ROW EXECUTE FUNCTION reject_historical_mutation();

CREATE VIEW visible_message AS SELECT m.* FROM message m
 WHERE NOT EXISTS (SELECT 1 FROM message_deletion d WHERE (d.workspace_id,d.message_id)=(m.workspace_id,m.id));

CREATE VIEW timeline_message AS
 SELECT m.id,m.workspace_id,m.sequence,m.author_id,CASE WHEN d.message_id IS NULL THEN m.content ELSE '' END AS content,
 m.created_at,m.actor_kind,m.reply_to_source_id,m.purpose,m.assistant_display_name,d.message_id IS NOT NULL AS deleted
 FROM message m LEFT JOIN message_deletion d ON (d.workspace_id,d.message_id)=(m.workspace_id,m.id);

CREATE VIEW deleted_message_file AS
 SELECT a.workspace_id,a.message_id,a.source_id FROM message_attachment a JOIN message_deletion d USING(workspace_id,message_id)
 UNION
 SELECT v.workspace_id,v.message_id,v.source_id FROM voice_message v JOIN message_deletion d USING(workspace_id,message_id);

CREATE OR REPLACE VIEW workspace_source AS
 SELECT m.id,m.workspace_id,m.content,m.author_id,u.name AS author_name,m.sequence,m.created_at,
 'message'::text AS kind,NULL::text AS title,NULL::text AS url,
 'Affermazione umana attribuita, non verificata indipendentemente.'::text AS qualification,
 NULL::uuid AS document_id,NULL::integer AS document_version,NULL::text AS content_hash
 FROM visible_message m JOIN "user" u ON u.id=m.author_id
 WHERE m.purpose NOT IN ('workstream_event','goal_event')
 UNION ALL
 SELECT s.id,s.workspace_id,coalesce(e.content,s.content),s.contributed_by,
 CASE WHEN s.kind='document' THEN 'Documento: '||s.title ELSE 'Fonte web: '||s.title END,
 NULL::integer,s.created_at,s.kind,s.title,s.url,
 s.qualification || CASE WHEN e.qualification IS NULL THEN '' ELSE ' '||e.qualification END,
 s.document_id,s.document_version,s.content_hash
 FROM available_external_source s LEFT JOIN document_processing p ON p.source_id=s.id
 LEFT JOIN document_extraction e ON e.source_id=s.id AND e.publication='published'
 WHERE p.source_id IS NULL OR (p.status='ready' AND e.attempt_id IS NOT NULL);
