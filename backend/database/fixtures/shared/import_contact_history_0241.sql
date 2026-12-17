-- Keep original workspace ids inside recorded payloads. The import changes
-- only the scope columns of these particular synthetic rows.
CREATE TEMP TABLE feed_before_import_0241 AS
SELECT cursor_token,change_payload FROM app_data.change_feed WHERE aggregate_id IN (SELECT contact_id FROM history_0241 UNION ALL SELECT attempt_id FROM attempts_0245);
SET CONSTRAINTS ALL IMMEDIATE;
SET LOCAL session_replication_role=replica;
DELETE FROM app_data.user_current_projects WHERE app_user_id IN (SELECT app_user_id FROM authors_0241);
UPDATE app_data.projects p SET workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag) WHERE p.project_id=h.project_id;
UPDATE app_data.contacts c SET workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag) WHERE c.contact_id=h.contact_id;
UPDATE app_data.change_feed g SET workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag)
WHERE g.aggregate_id IN (h.contact_id,'0245-'||h.tag||'-linked','0245-'||h.tag||'-unanswered');
UPDATE app_data.contact_attempts a SET workspace_id=o.workspace_id
FROM attempts_0245 x JOIN organizations_0241 o USING(tag) WHERE a.attempt_id=x.attempt_id;
SET LOCAL session_replication_role=origin;
