-- Complete personal expiry using the membership receipt already produced by
-- 0237. Give the active control owner only the synthetic project capability.
SELECT app_private.expire_due_account_workspace_and_memberships_v1((context->>'actor')::uuid,cycle) FROM proof;

CREATE TEMP TABLE successor_project_membership_0264 AS
SELECT assigned.*
FROM proof p CROSS JOIN control c
JOIN app_data.organization_memberships m ON m.app_user_id=c.app_user_id
CROSS JOIN LATERAL app_private.assign_organization_project_member_v1(
  c.app_user_id,gen_random_uuid(),m.organization_workspace_id,(p.context->>'project')::uuid,m.organization_membership_id
) assigned
WHERE m.organization_workspace_id=(p.context->>'workspace')::uuid;

INSERT INTO app_data.management_report_capability_grants (
  capability_grant_id, project_membership_id, capability_id, active_from_utc
)
SELECT gen_random_uuid(),project_membership_id,'release_management_reports',clock_timestamp()
FROM successor_project_membership_0264;

CREATE TEMP TABLE successor_release_0264(family text PRIMARY KEY,request_id uuid NOT NULL);
DO $successor$
DECLARE
  p record;
  f record;
  successor_id uuid := (SELECT app_user_id FROM control);
  successor_membership_id uuid := (SELECT project_membership_id FROM successor_project_membership_0264);
  project uuid;
  successor_request uuid;
  successor_receipt jsonb;
  replay jsonb;
  release_before_replay jsonb;
  successor_row jsonb;
  original_row jsonb;
  release_count bigint;
BEGIN
  SELECT * INTO STRICT p FROM proof;
  project:=(p.context->>'project')::uuid;
  IF NOT EXISTS (SELECT FROM app_private.personal_workspace_purge_completions_v1
      WHERE deletion_request_id=p.cycle)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=(p.context->>'actor')::uuid)
  THEN RAISE EXCEPTION '0264 original publisher did not complete personal expiry'; END IF;

  FOR f IN SELECT * FROM families_0237 JOIN original_release USING(family) LOOP
    successor_request:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||f.family||'_week_v2')
      INTO STRICT successor_receipt USING successor_request,successor_id,project;
    EXECUTE format('SELECT to_jsonb(r) FROM app_private.%I r WHERE release_request_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO STRICT successor_row USING successor_request;
    EXECUTE format('SELECT to_jsonb(r) FROM app_private.%I r WHERE release_request_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO STRICT original_row USING f.release_id;
    EXECUTE format('SELECT count(*) FROM app_private.%I WHERE project_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO release_count USING project;

    IF release_count<>2 OR original_row IS DISTINCT FROM f.document
      OR successor_receipt->>'result_status' IS DISTINCT FROM 'approved'
      OR successor_row->'result_document' IS DISTINCT FROM successor_receipt
      OR successor_row->>'requested_by_app_user_id' IS DISTINCT FROM successor_id::text
      OR successor_row->>'project_membership_id' IS DISTINCT FROM successor_membership_id::text
      OR successor_row->>'prior_snapshot_id' IS DISTINCT FROM original_row->>'snapshot_id'
      OR successor_row->>'snapshot_id' IS NULL
      OR successor_row->>'source_change_sequence' IS DISTINCT FROM original_row->>'source_change_sequence'
    THEN RAISE EXCEPTION '0264 % successor release did not preserve original lineage: %',f.family,successor_receipt; END IF;

    release_before_replay:=pg_temp.fixture_database_state();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||f.family||'_week_v2')
      INTO STRICT replay USING successor_request,successor_id,project;
    IF replay IS DISTINCT FROM successor_receipt OR release_before_replay IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0264 % successor replay changed preserved state',f.family; END IF;
    INSERT INTO successor_release_0264 VALUES(f.family,successor_request);
  END LOOP;
END
$successor$;
