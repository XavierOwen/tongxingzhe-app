-- Finish the independently requested organization lifecycle after 0264.
CREATE TEMP TABLE purged_scope_0265 AS
SELECT (p.context->>'actor')::uuid AS original_actor,
  (p.context->>'workspace')::uuid AS organization_workspace_id,
  (p.context->>'project')::uuid AS project_id,p.cycle AS account_cycle,
  c.workspace_id AS control_workspace_id,r.deletion_request_id
FROM proof p CROSS JOIN control c
CROSS JOIN LATERAL app_private.request_organization_deletion_v1(
  c.app_user_id,gen_random_uuid(),(p.context->>'workspace')::uuid
) r;

-- Move only the synthetic organization request to its due time.
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current c
SET effective_at_utc=now()-interval '721 hours',purge_after_utc=now()-interval '1 hour'
FROM purged_scope_0265 s WHERE c.organization_workspace_id=s.organization_workspace_id;
UPDATE app_private.organization_deletion_request_claims c
SET effective_at_utc=d.effective_at_utc,purge_after_utc=d.purge_after_utc
FROM app_private.organization_deletion_current d JOIN purged_scope_0265 s USING(organization_workspace_id)
WHERE c.request_id=s.deletion_request_id;
UPDATE app_private.organization_deletion_audit_events e SET occurred_at_utc=d.effective_at_utc
FROM app_private.organization_deletion_current d JOIN purged_scope_0265 s USING(organization_workspace_id)
WHERE e.request_id=s.deletion_request_id;
UPDATE app_data.workspaces w SET deleted_at=d.effective_at_utc
FROM app_private.organization_deletion_current d JOIN purged_scope_0265 s USING(organization_workspace_id)
WHERE w.workspace_id=s.organization_workspace_id;
SET LOCAL session_replication_role=origin;

CREATE TEMP TABLE report_request_keys_0265 AS
SELECT family,release_id AS request_id FROM families_0237
UNION ALL SELECT family,request_id FROM successor_release_0264;
CREATE TEMP TABLE report_claims_0265 AS
SELECT live.* FROM app_private.management_report_release_request_claims live
JOIN report_request_keys_0265 r ON r.request_id=live.release_request_id;
CREATE TEMP VIEW report_tombstones_0265 AS
SELECT t.* FROM app_private.organization_purge_request_tombstones t
WHERE EXISTS (SELECT FROM report_claims_0265 r WHERE r.release_family_id=t.claim_family);
CREATE TEMP TABLE expected_report_tombstones_0265 AS TABLE report_tombstones_0265;

DO $purge$
DECLARE
  a record;
  family_row record;
  first_call record;
  replay record;
  saved jsonb;
  count_remaining bigint;
  account_receipts jsonb;
  report_receipts jsonb;
BEGIN
  SELECT * INTO STRICT a FROM purged_scope_0265;
  SELECT jsonb_build_array(to_jsonb(w),to_jsonb(m),to_jsonb(c)) INTO STRICT account_receipts
  FROM app_private.personal_workspace_purge_completions_v1 w
  JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
  JOIN app_private.account_governance_unlink_completions_v1 c USING(deletion_request_id)
  WHERE deletion_request_id=a.account_cycle;

  IF (SELECT count(*) FROM report_claims_0265)<>10 OR
    (SELECT count(*) FROM pg_temp.direct_account_fk_counts_0254(a.original_actor) scope
      JOIN families_0237 f ON scope.table_name::text='management_'||f.family||'_week_v2_releases'
      WHERE scope.schema_name='app_private' AND scope.column_name='requested_by_app_user_id'
        AND scope.reference_count=1)<>5
  THEN RAISE EXCEPTION '0265 missing baseline and successor chains for organization purge'; END IF;

  SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(a.organization_workspace_id,a.deletion_request_id);
  INSERT INTO expected_report_tombstones_0265(claim_family,request_uuid,purge_completed_at_utc)
  SELECT release_family_id,release_request_id,first_call.purge_completed_at_utc FROM report_claims_0265;
  SELECT jsonb_agg(to_jsonb(t) ORDER BY claim_family,request_uuid) INTO report_receipts
  FROM expected_report_tombstones_0265 t;
  IF first_call.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.organization_workspace_id)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.control_workspace_id)
    OR EXISTS (SELECT FROM app_private.management_report_release_request_claims live
       JOIN report_claims_0265 expected ON expected.release_request_id=live.release_request_id)
    OR report_receipts IS DISTINCT FROM (
      SELECT jsonb_agg(to_jsonb(t) ORDER BY claim_family,request_uuid) FROM report_tombstones_0265 t
    ) OR (SELECT jsonb_object_agg(table_name,reference_count)
      FROM pg_temp.direct_account_fk_counts_0254(a.original_actor))
        IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0265 purge did not remove report references and preserve exact tombstones'; END IF;

  FOR family_row IN SELECT * FROM families_0237 LOOP
    EXECUTE format('SELECT count(*) FROM app_private.%I WHERE project_id=$1',
      'management_'||family_row.family||'_week_v2_releases') INTO count_remaining USING a.project_id;
    IF count_remaining<>0 THEN RAISE EXCEPTION '0265 % project report history remains',family_row.family; END IF;
  END LOOP;

  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(a.organization_workspace_id,a.deletion_request_id);
  IF first_call IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0265 organization purge replay affected retained state'; END IF;

  -- The real external identity provider is outside this disposable database.
  DELETE FROM app_data.external_identities WHERE app_user_id=a.original_actor;
  DELETE FROM app_data.app_users WHERE app_user_id=a.original_actor;
  IF NOT FOUND OR account_receipts IS DISTINCT FROM (
    SELECT jsonb_build_array(to_jsonb(w),to_jsonb(m),to_jsonb(c))
    FROM app_private.personal_workspace_purge_completions_v1 w
    JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
    JOIN app_private.account_governance_unlink_completions_v1 c USING(deletion_request_id)
    WHERE deletion_request_id=a.account_cycle
  ) OR report_receipts IS DISTINCT FROM (
    SELECT jsonb_agg(to_jsonb(t) ORDER BY claim_family,request_uuid) FROM report_tombstones_0265 t
  ) THEN RAISE EXCEPTION '0265 removing synthetic identity changed retained evidence'; END IF;
END
$purge$;
