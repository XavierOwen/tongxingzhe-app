CREATE FUNCTION pg_temp.personal_scope_0278(actor uuid,workspace uuid,project uuid) RETURNS boolean
LANGUAGE sql STABLE AS $scope$
SELECT EXISTS (SELECT FROM app_data.workspaces w WHERE w.workspace_id=$2 AND w.workspace_kind='personal' AND w.personal_owner_app_user_id=$1)
  AND ($3 IS NULL OR EXISTS (SELECT FROM app_data.projects p WHERE p.project_id=$3 AND p.workspace_id=$2))
$scope$;

-- Keep the actual row keys, each independent root and the complete original
-- row. The root arrays ensure a mismatched actor or workspace cannot hide an
-- artifact tied to the account through a separate reference.
CREATE TEMP VIEW artifact_rows_0278 AS
SELECT 'csv_preview'::text AS kind,v.tableoid AS relation_id,jsonb_build_object('preview_id',v.preview_id) AS row_key,
  v.actor_app_user_id AS actor_id,v.workspace_id,v.project_id,
  ARRAY[v.workspace_id,p.workspace_id] AS related_workspaces,ARRAY[v.actor_app_user_id,w.personal_owner_app_user_id] AS related_actors,
  pg_temp.personal_scope_0278(v.actor_app_user_id,v.workspace_id,v.project_id) AS valid_source,to_jsonb(v) AS document,v.ctid AS row_version
FROM app_private.personal_target_csv_import_previews v LEFT JOIN app_data.workspaces w USING(workspace_id)
LEFT JOIN app_data.projects p USING(project_id)

UNION ALL SELECT 'csv_claim',c.tableoid,jsonb_build_object('actor_app_user_id',c.actor_app_user_id,'request_id',c.request_id),
  c.actor_app_user_id,c.workspace_id,c.project_id,
  ARRAY[c.workspace_id,v.workspace_id,p.workspace_id]||coalesce(created.workspaces,'{}'::uuid[]),
  ARRAY[c.actor_app_user_id,v.actor_app_user_id,w.personal_owner_app_user_id]||coalesce(created.actors,'{}'::uuid[]),
  (pg_temp.personal_scope_0278(c.actor_app_user_id,c.workspace_id,c.project_id)
    AND (c.actor_app_user_id,c.workspace_id,c.project_id,c.hint_count)=
      (v.actor_app_user_id,v.workspace_id,v.project_id,cardinality(v.hinted_rows))
    AND c.completed_at_utc>=v.previewed_at_utc
    AND jsonb_array_length(c.actions)=c.row_count
    AND CASE WHEN c.outcome='confirmed' THEN
      (c.rows_fingerprint,c.row_count)=(v.rows_fingerprint,v.row_count)
      AND c.created_count=(SELECT count(*) FROM jsonb_array_elements_text(c.actions) action WHERE action IN ('create','create_separate'))
      ELSE c.created_count=0 END
    AND created.n=c.created_count AND created.distinct_targets=c.created_count AND created.distinct_rows=c.created_count
    AND coalesce(created.valid_targets,true)),to_jsonb(c),c.ctid
FROM app_private.personal_target_csv_import_request_claims c LEFT JOIN app_private.personal_target_csv_import_previews v USING(preview_id)
LEFT JOIN app_data.workspaces w ON w.workspace_id=c.workspace_id LEFT JOIN app_data.projects p ON p.project_id=c.project_id
LEFT JOIN LATERAL (
  SELECT count(*) AS n,count(DISTINCT item->>'target_id') AS distinct_targets,
    count(DISTINCT item->>'row_number') AS distinct_rows,array_agg(t.workspace_id) AS workspaces,
    array_agg(t.created_by_app_user_id) AS actors,
    bool_and((t.promotion_target_id IS NOT NULL AND t.workspace_id=c.workspace_id AND t.created_by_app_user_id=c.actor_app_user_id
      AND (item->>'row_number')::int BETWEEN 1 AND c.row_count
      AND c.actions->>((item->>'row_number')::int-1) IN ('create','create_separate')) IS TRUE) AS valid_targets
  FROM jsonb_array_elements(c.created_targets) item LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=(item->>'target_id')::uuid
) created ON true

UNION ALL SELECT 'csv_audit',e.tableoid,jsonb_build_object('audit_event_id',e.audit_event_id),
  e.actor_app_user_id,e.workspace_id,NULL::uuid,
  ARRAY[e.workspace_id,v.workspace_id,c.workspace_id],ARRAY[e.actor_app_user_id,v.actor_app_user_id,c.actor_app_user_id,w.personal_owner_app_user_id],
  (pg_temp.personal_scope_0278(e.actor_app_user_id,e.workspace_id,NULL)
    AND (e.actor_app_user_id,e.workspace_id)=(v.actor_app_user_id,v.workspace_id)
    AND CASE WHEN e.phase='preview' THEN e.request_id IS NULL
      AND (e.row_count,e.hint_count,e.occurred_at_utc)=(v.row_count,cardinality(v.hinted_rows),v.previewed_at_utc)
      ELSE (e.actor_app_user_id,e.workspace_id,e.preview_id,e.request_id,e.outcome,e.row_count,e.hint_count,e.created_count,e.occurred_at_utc)=
        (c.actor_app_user_id,c.workspace_id,c.preview_id,c.request_id,c.outcome,c.row_count,c.hint_count,c.created_count,c.completed_at_utc) END),to_jsonb(e),e.ctid
FROM app_private.personal_target_csv_import_audit_events e LEFT JOIN app_data.workspaces w USING(workspace_id)
LEFT JOIN app_private.personal_target_csv_import_previews v USING(preview_id)
LEFT JOIN app_private.personal_target_csv_import_request_claims c ON e.phase='confirm'
  AND (c.preview_id=e.preview_id OR (c.actor_app_user_id=e.actor_app_user_id AND c.request_id=e.request_id))

UNION ALL SELECT 'export',e.tableoid,jsonb_build_object('export_event_id',e.export_event_id),e.actor_app_user_id,e.workspace_id,NULL::uuid,
  ARRAY[e.workspace_id],ARRAY[e.actor_app_user_id,w.personal_owner_app_user_id],
  pg_temp.personal_scope_0278(e.actor_app_user_id,e.workspace_id,NULL),to_jsonb(e),e.ctid
FROM app_private.personal_target_pii_export_events e LEFT JOIN app_data.workspaces w USING(workspace_id)

UNION ALL SELECT 'pair_receipt',r.tableoid,jsonb_build_object('preview_id',r.preview_id),r.actor_app_user_id,r.workspace_id,NULL::uuid,
  ARRAY[r.workspace_id,first.workspace_id,second.workspace_id,first_assigned.workspace_id,second_assigned.workspace_id],
  ARRAY[r.actor_app_user_id,w.personal_owner_app_user_id,fa.app_user_id,sa.app_user_id,first.created_by_app_user_id,second.created_by_app_user_id],
  (pg_temp.personal_scope_0278(r.actor_app_user_id,r.workspace_id,NULL)
    AND first.workspace_id=r.workspace_id AND second.workspace_id=r.workspace_id
    AND fa.app_user_id=r.actor_app_user_id AND sa.app_user_id=r.actor_app_user_id
    AND fa.promotion_target_id=r.first_target_id AND sa.promotion_target_id=r.second_target_id
    AND fa.assigned_at<=r.previewed_at_utc AND (fa.ended_at IS NULL OR fa.ended_at>r.previewed_at_utc)
    AND sa.assigned_at<=r.previewed_at_utc AND (sa.ended_at IS NULL OR sa.ended_at>r.previewed_at_utc)),to_jsonb(r),r.ctid
FROM app_private.personal_target_pair_preview_receipts r LEFT JOIN app_data.workspaces w USING(workspace_id)
LEFT JOIN app_data.promotion_targets first ON first.promotion_target_id=r.first_target_id
LEFT JOIN app_data.promotion_targets second ON second.promotion_target_id=r.second_target_id
LEFT JOIN app_data.promotion_target_assignments fa ON fa.assignment_id=r.first_assignment_id
LEFT JOIN app_data.promotion_target_assignments sa ON sa.assignment_id=r.second_assignment_id
LEFT JOIN app_data.promotion_targets first_assigned ON first_assigned.promotion_target_id=fa.promotion_target_id
LEFT JOIN app_data.promotion_targets second_assigned ON second_assigned.promotion_target_id=sa.promotion_target_id

UNION ALL SELECT 'pair_audit',e.tableoid,jsonb_build_object('audit_event_id',e.audit_event_id),e.actor_app_user_id,e.workspace_id,NULL::uuid,
  ARRAY[e.workspace_id],ARRAY[e.actor_app_user_id,w.personal_owner_app_user_id],
  pg_temp.personal_scope_0278(e.actor_app_user_id,e.workspace_id,NULL),to_jsonb(e),e.ctid
FROM app_private.personal_target_pair_preview_audit_events e LEFT JOIN app_data.workspaces w USING(workspace_id)

UNION ALL SELECT 'assignment_end',e.tableoid,jsonb_build_object('assignment_id',e.assignment_id),e.actor_app_user_id,e.workspace_id,e.project_id,
  ARRAY[e.workspace_id,p.workspace_id,t.workspace_id],ARRAY[e.actor_app_user_id,w.personal_owner_app_user_id,a.app_user_id,t.created_by_app_user_id],
  (pg_temp.personal_scope_0278(e.actor_app_user_id,e.workspace_id,e.project_id)
    AND a.app_user_id=e.actor_app_user_id AND t.workspace_id=e.workspace_id AND a.ended_at=e.ended_at_utc AND a.end_reason=e.reason),to_jsonb(e),e.ctid
FROM app_private.personal_target_assignment_end_events_v1 e LEFT JOIN app_data.workspaces w USING(workspace_id)
LEFT JOIN app_data.projects p ON p.project_id=e.project_id LEFT JOIN app_data.promotion_target_assignments a USING(assignment_id)
LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=a.promotion_target_id;
