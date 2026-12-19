-- Only the rollback experiment admits the candidate historical identity.
SAVEPOINT transition_0274;
ALTER TABLE app_data.organization_memberships
  ADD COLUMN deleted_author_key uuid, ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1
    AND (deleted_author_key IS NULL OR inactive_from_utc IS NOT NULL)),
  ADD UNIQUE (organization_workspace_id,organization_membership_id,deleted_author_key);

DO $columns$
DECLARE a record; queries text[]:='{}';
BEGIN
  FOR a IN TABLE audit_relations_0274 LOOP
    EXECUTE format('ALTER TABLE %s ADD COLUMN deleted_author_key uuid,
      ALTER COLUMN requested_by_app_user_id DROP NOT NULL,
      ADD CHECK (num_nonnulls(requested_by_app_user_id,deleted_author_key)=1),
      ADD FOREIGN KEY (organization_workspace_id,organization_membership_id,deleted_author_key)
        REFERENCES app_data.organization_memberships(organization_workspace_id,organization_membership_id,deleted_author_key)',a.relation);
    queries:=array_append(queries,format('SELECT t.tableoid AS relation_id,t.%I AS event_id,t.ctid AS row_version,
      t.requested_by_app_user_id,t.deleted_author_key,t.organization_workspace_id,t.organization_membership_id,
      t.project_membership_id,t.project_id,%L::text AS expected_capability,%L::text AS family,to_jsonb(t) AS document FROM %s t',
      a.id_column,a.capability,a.report_family,a.relation));
  END LOOP;
  EXECUTE 'CREATE TEMP VIEW audit_0274 AS '||array_to_string(queries,' UNION ALL ');
END
$columns$;

CREATE TEMP TABLE changes_0274(relation oid,row_id uuid,author_key uuid NOT NULL,PRIMARY KEY(relation,row_id)) ON COMMIT DROP;
DO $guards$
DECLARE guard regprocedure; original text; actor_column text; id_expression text; branch text;
BEGIN
  FOR guard,actor_column,id_expression IN SELECT * FROM (VALUES
    ('app_private.protect_membership_history_v1()'::regprocedure,'app_user_id',$id$to_jsonb(OLD)->>'organization_membership_id'$id$),
    ('app_private.reject_management_report_history_mutation()'::regprocedure,'requested_by_app_user_id',
      $id$coalesce(to_jsonb(OLD)->>'access_event_id',to_jsonb(OLD)->>'export_event_id')$id$)
  ) rules(fn,actor_name,row_id) LOOP
    original:=pg_get_functiondef(guard);
    branch:=format($rule$
  IF TG_OP='UPDATE' THEN
    IF to_jsonb(OLD)->>%1$L IS NOT NULL AND to_jsonb(NEW)->>%1$L IS NULL
      AND to_jsonb(OLD)->>'deleted_author_key' IS NULL
      AND (to_jsonb(OLD)-%1$L-'deleted_author_key')=(to_jsonb(NEW)-%1$L-'deleted_author_key')
      AND EXISTS (SELECT FROM pg_temp.changes_0274 x WHERE x.relation=TG_RELID
        AND x.row_id=(%2$s)::uuid AND x.author_key=(to_jsonb(NEW)->>'deleted_author_key')::uuid)
    THEN RETURN NEW; END IF;
  END IF;
$rule$,actor_column,id_expression);
    IF length(original)-length(replace(original,E'\nBEGIN\n',''))<>7 THEN RAISE EXCEPTION '0274 guard definition drift'; END IF;
    EXECUTE replace(original,E'\nBEGIN\n',E'\nBEGIN\n'||branch);
  END LOOP;
END
$guards$;

-- Derive attribution independently from the account, membership, project
-- membership and each grant. A mistyped field cannot hide a candidate row.
CREATE TEMP VIEW access_sources_0274 AS
WITH evidence AS (
  SELECT a.*,coalesce((document->>'authorization_reference_at_utc')::timestamptz,(document->>'requested_at_utc')::timestamptz) AS reference_at,
    coalesce((document->>'capability_grant_id')::uuid,(document->>'export_capability_grant_id')::uuid) AS primary_grant,
    (document->>'view_capability_grant_id')::uuid AS view_grant
  FROM audit_0274 a
)
SELECT a.*,m.app_user_id AS member_actor,pm_owner.app_user_id AS project_actor,
  g_owner.app_user_id AS grant_actor,vg_owner.app_user_id AS view_actor,
  (m.organization_workspace_id=a.organization_workspace_id AND p.workspace_id=m.organization_workspace_id
    AND pm.organization_membership_id=m.organization_membership_id AND pm.project_id=p.project_id
    AND g.project_membership_id=pm.project_membership_id AND g.capability_id=a.expected_capability
    AND (m.app_user_id,m.deleted_author_key) IS NOT DISTINCT FROM (a.requested_by_app_user_id,a.deleted_author_key)
    AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> a.reference_at
    AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> a.reference_at
    AND tstzrange(g.active_from_utc,g.inactive_from_utc,'[)') @> a.reference_at
    AND CASE WHEN a.expected_capability='export_management_reports'
      THEN vg.project_membership_id=pm.project_membership_id AND vg.capability_id='view_anonymous_analytics'
        AND tstzrange(vg.active_from_utc,vg.inactive_from_utc,'[)') @> a.reference_at
      ELSE a.document->>'capability_id'=a.expected_capability END
    AND CASE WHEN a.family IS NULL THEN true
      WHEN a.document->>'result_status'='not_found' THEN a.document->>'resolved_snapshot_id' IS NULL AND NOT EXISTS (
        SELECT FROM app_private.management_report_snapshots snapshot
        WHERE snapshot.snapshot_id=(a.document->>'requested_snapshot_id')::uuid AND snapshot.project_id=a.project_id)
      ELSE rs.project_id=a.project_id AND rs.snapshot_id=(a.document->>'requested_snapshot_id')::uuid
      END) AS valid_source,
  (m.inactive_from_utc<=now() AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()
    AND (a.expected_capability<>'export_management_reports' OR vg.inactive_from_utc<=now())) AS ended
FROM evidence a
LEFT JOIN app_data.projects p ON p.project_id=a.project_id
LEFT JOIN app_data.organization_memberships m USING(organization_membership_id)
LEFT JOIN app_data.project_memberships pm ON pm.project_membership_id=a.project_membership_id
LEFT JOIN app_data.organization_memberships pm_owner ON pm_owner.organization_membership_id=pm.organization_membership_id
LEFT JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=a.primary_grant
LEFT JOIN app_data.project_memberships g_pm ON g_pm.project_membership_id=g.project_membership_id
LEFT JOIN app_data.organization_memberships g_owner ON g_owner.organization_membership_id=g_pm.organization_membership_id
LEFT JOIN app_data.management_report_capability_grants vg ON vg.capability_grant_id=a.view_grant
LEFT JOIN app_data.project_memberships vg_pm ON vg_pm.project_membership_id=vg.project_membership_id
LEFT JOIN app_data.organization_memberships vg_owner ON vg_owner.organization_membership_id=vg_pm.organization_membership_id
LEFT JOIN app_private.management_report_snapshots rs ON rs.snapshot_id=(a.document->>'resolved_snapshot_id')::uuid;

CREATE FUNCTION pg_temp.unlink_reader_0274(actor uuid,cycle_id uuid) RETURNS integer
LANGUAGE plpgsql AS $transition$
DECLARE a record; total integer; affected integer;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle_id);
  IF NOT EXISTS (
    SELECT FROM scope_0274 s JOIN app_private.account_membership_end_completions_v1 m ON m.deletion_request_id=s.cycle
    JOIN app_private.personal_workspace_purge_completions_v1 w USING(deletion_request_id)
    JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
    WHERE s.actor_id=actor AND s.cycle=cycle_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor AND (inactive_from_utc IS NULL OR inactive_from_utc>now()))
  THEN RAISE EXCEPTION '0274 requires completed expiry'; END IF;
  IF EXISTS (SELECT FROM access_sources_0274
    WHERE actor IN (requested_by_app_user_id,member_actor,project_actor,grant_actor,view_actor)
      AND (valid_source AND ended) IS NOT TRUE)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0274 inconsistent audit source'; END IF;
  IF NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor) THEN RETURN 0; END IF;

  WITH keys AS MATERIALIZED (
    SELECT organization_workspace_id,gen_random_uuid() AS author_key FROM app_data.organization_memberships
    WHERE app_user_id=actor GROUP BY organization_workspace_id
  )
  INSERT INTO changes_0274
  SELECT m.tableoid,m.organization_membership_id,k.author_key
    FROM app_data.organization_memberships m JOIN keys k USING(organization_workspace_id) WHERE m.app_user_id=actor
  UNION ALL SELECT r.relation_id,r.event_id,k.author_key
    FROM audit_0274 r JOIN keys k USING(organization_workspace_id) WHERE r.requested_by_app_user_id=actor;

  UPDATE app_data.organization_memberships m SET app_user_id=NULL,deleted_author_key=x.author_key
  FROM changes_0274 x WHERE x.relation=m.tableoid AND x.row_id=m.organization_membership_id AND m.app_user_id=actor;
  GET DIAGNOSTICS total=ROW_COUNT;
  FOR a IN SELECT * FROM audit_relations_0274 ORDER BY relation::text LOOP
    EXECUTE format('UPDATE %s t SET requested_by_app_user_id=NULL,deleted_author_key=x.author_key
      FROM changes_0274 x WHERE x.relation=t.tableoid AND x.row_id=t.%I AND t.requested_by_app_user_id=$1',a.relation,a.id_column)
      USING actor;
    GET DIAGNOSTICS affected=ROW_COUNT;
    total:=total+affected;
  END LOOP;
  IF total<>(SELECT count(*) FROM changes_0274)
    OR EXISTS (SELECT FROM access_sources_0274 r JOIN changes_0274 x ON x.relation=r.relation_id AND x.row_id=r.event_id
      WHERE (r.valid_source AND r.ended) IS NOT TRUE OR r.deleted_author_key IS DISTINCT FROM x.author_key)
  THEN RAISE EXCEPTION '0274 incomplete transition'; END IF;
  DELETE FROM changes_0274;
  RETURN total;
END
$transition$;
