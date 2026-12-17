CREATE TEMP VIEW history_graph_0241 AS
SELECT h.tag,w.cmd,c.contact_id,c.lifecycle_status,c.current_revision,
  to_jsonb(p) AS receipt,to_jsonb(g) AS event,to_jsonb(e) AS audit,to_jsonb(v) AS revision
FROM written_0241 w JOIN history_0241 h USING(tag) JOIN organizations_0241 o USING(tag)
JOIN app_data.processed_commands p ON p.app_user_id=h.app_user_id AND p.command_id=w.cmd
  AND p.aggregate_id=h.contact_id AND p.server_cursor=w.server_cursor::uuid
JOIN app_data.change_feed g ON g.cursor_token=p.server_cursor AND g.app_user_id=h.app_user_id
  AND (g.workspace_id,g.project_id,g.aggregate_id,g.revision_number)=(o.workspace_id,h.project_id,h.contact_id,w.revision)
JOIN app_data.contact_audit_events e ON e.app_user_id=h.app_user_id AND e.command_id=p.command_id
  AND (e.contact_id,e.revision_number,e.event_type)=(h.contact_id,w.revision,g.change_type)
JOIN app_data.contacts c ON c.contact_id=h.contact_id AND c.workspace_id=o.workspace_id AND c.project_id=h.project_id
JOIN app_data.contact_revisions v ON v.contact_id=c.contact_id AND v.revision_number=w.revision
  AND v.revised_by_app_user_id=h.app_user_id;
