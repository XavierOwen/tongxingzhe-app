\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\if :{?check_0226_ended_members}
CREATE TEMP TABLE actor_0226 AS TABLE public.fixture_0226_ended_members;
CREATE TEMP TABLE project_assignments_0226 AS TABLE public.fixture_0226_member_projects;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0226_member_state)
  THEN RAISE EXCEPTION '0272 upgrade changed member history'; END IF;
END
$upgrade$;
\else
\set subject_0226 'fixture-0272-ended-history'
\ir shared/seed_0226_memberships.sql
SET CONSTRAINTS ALL IMMEDIATE;
\if :{?seed_0226_ended_members}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0272 requires a populated 0226 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0226_ended_members AS TABLE actor_0226;
CREATE TABLE public.fixture_0226_member_projects AS TABLE project_assignments_0226;
CREATE TABLE public.fixture_0226_member_state AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE schema_before_0272 AS
SELECT pg_get_functiondef('app_private.protect_membership_history_v1()'::regprocedure) AS history_guard,
  pg_temp.fixture_database_state() AS state;

CREATE FUNCTION pg_temp.expire_members_0272() RETURNS void
LANGUAGE plpgsql AS $expiry$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE deletion_request_id=a.cycle;
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=a.cycle;
  SET LOCAL session_replication_role=origin;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
END
$expiry$;

-- Probe only whether closed membership rows can retain their existing keys
-- without the original account reference. This is deliberately a temporary,
-- limited representation experiment. The lasting identity contract needs
-- separate acceptance.
CREATE FUNCTION pg_temp.detach_members_0272() RETURNS void
LANGUAGE plpgsql AS $candidate$
DECLARE
  a record;
  member_ids uuid[];
  original jsonb:=pg_temp.fixture_database_state();
  expected_members jsonb;
  definition text;
  anchor constant text:='  IF to_jsonb(NEW) - ''inactive_from_utc''';
  sample_only text;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT array_agg(organization_membership_id ORDER BY organization_membership_id) INTO member_ids
  FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id AND inactive_from_utc IS NOT NULL;
  IF cardinality(member_ids)<>2 OR EXISTS (SELECT FROM app_data.organization_memberships
      WHERE app_user_id=a.app_user_id AND inactive_from_utc IS NULL)
  THEN RAISE EXCEPTION '0272 requires two completed synthetic memberships'; END IF;

  ALTER TABLE app_data.organization_memberships ALTER COLUMN app_user_id DROP NOT NULL,
    ADD CONSTRAINT closed_membership_0272 CHECK(app_user_id IS NOT NULL OR inactive_from_utc IS NOT NULL);
  BEGIN
    UPDATE app_data.organization_memberships SET app_user_id=NULL WHERE organization_membership_id=ANY(member_ids);
    RAISE EXCEPTION '0272 existing immutable history rule accepted detachment';
  EXCEPTION WHEN object_not_in_prerequisite_state THEN
    IF SQLERRM<>'membership authorization history is append-only' THEN RAISE; END IF;
  END;
  IF original IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0272 rejected identity change was not atomic'; END IF;

  definition:=pg_get_functiondef('app_private.protect_membership_history_v1()'::regprocedure);
  IF length(definition)-length(replace(definition,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0272 history guard changed'; END IF;
  -- Scope the hypothetical branch to the two known rows and the single
  -- synthetic user. All existing period/owner validators remain enabled.
  sample_only:=format($rule$
  IF TG_OP='UPDATE' AND TG_RELID='app_data.organization_memberships'::regclass THEN
    IF OLD.organization_membership_id=ANY(%L::uuid[]) AND OLD.app_user_id=%L::uuid
      AND NEW.app_user_id IS NULL AND OLD.inactive_from_utc IS NOT NULL
      AND to_jsonb(OLD)-'app_user_id'=to_jsonb(NEW)-'app_user_id'
    THEN RETURN NEW; END IF;
  END IF;
$rule$,member_ids,a.app_user_id);
  EXECUTE replace(definition,anchor,sample_only||anchor);

  SELECT jsonb_agg(row_data ORDER BY row_data::text) INTO expected_members FROM (
    SELECT CASE WHEN (m->>'organization_membership_id')::uuid=ANY(member_ids)
      THEN jsonb_set(m,'{app_user_id}','null'::jsonb) ELSE m END AS row_data
    FROM jsonb_array_elements(original->'app_data.organization_memberships') m
  ) adjusted;
  UPDATE app_data.organization_memberships SET app_user_id=NULL WHERE organization_membership_id=ANY(member_ids);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF pg_temp.fixture_database_state()->'app_data.organization_memberships' IS DISTINCT FROM expected_members
    OR pg_temp.fixture_database_state()-'app_data.organization_memberships' IS DISTINCT FROM original-'app_data.organization_memberships'
  THEN RAISE EXCEPTION '0272 hypothetical representation changed other history'; END IF;
END
$candidate$;

CREATE FUNCTION pg_temp.due_org_0272(workspace_id uuid) RETURNS uuid
LANGUAGE plpgsql AS $organization$
DECLARE a record; cycle uuid:=gen_random_uuid();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  PERFORM app_private.request_organization_deletion_v1(a.other_id,cycle,workspace_id);
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.organization_deletion_current c
    SET effective_at_utc=now()-interval '721 hours',purge_after_utc=now()-interval '1 hour'
  WHERE c.organization_workspace_id=workspace_id;
  UPDATE app_private.organization_deletion_request_claims c
    SET effective_at_utc=d.effective_at_utc,purge_after_utc=d.purge_after_utc
  FROM app_private.organization_deletion_current d WHERE c.request_id=cycle AND d.deletion_request_id=cycle;
  UPDATE app_private.organization_deletion_audit_events e SET occurred_at_utc=d.effective_at_utc
  FROM app_private.organization_deletion_current d WHERE e.request_id=cycle AND d.deletion_request_id=cycle;
  UPDATE app_data.workspaces w SET deleted_at=d.effective_at_utc
  FROM app_private.organization_deletion_current d WHERE w.workspace_id=d.organization_workspace_id AND d.deletion_request_id=cycle;
  SET LOCAL session_replication_role=origin;
  RETURN cycle;
END
$organization$;

SAVEPOINT no_reports_0272;
SELECT pg_temp.expire_members_0272();
SELECT pg_temp.detach_members_0272();
CREATE TEMP VIEW other_history_0272 AS
WITH members AS (
  SELECT m.* FROM app_data.organization_memberships m CROSS JOIN actor_0226 a
  WHERE m.organization_workspace_id=a.second_org_id
), projects AS (
  SELECT p.* FROM app_data.project_memberships p JOIN members m USING(organization_membership_id)
)
SELECT jsonb_build_array(
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM members m),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id)
    FROM app_data.organization_owner_assignments o JOIN members m USING(organization_membership_id)),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM projects p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id)
    FROM app_data.management_report_capability_grants g JOIN projects p USING(project_membership_id))
) AS history;
DO $retirement$
DECLARE a record; cycle uuid; purged record; replay record; saved jsonb; other_history jsonb; account_receipts jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0272 unexpected direct references in no-report sample'; END IF;

  SELECT history INTO STRICT other_history FROM other_history_0272;
  SELECT jsonb_build_array(to_jsonb(w),to_jsonb(m),to_jsonb(g)) INTO STRICT account_receipts
  FROM app_private.personal_workspace_purge_completions_v1 w
  JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
  JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
  WHERE deletion_request_id=a.cycle;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR NOT EXISTS (SELECT FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id=a.cycle)
    OR NOT EXISTS (SELECT FROM app_private.account_membership_end_completions_v1 WHERE deletion_request_id=a.cycle)
  THEN RAISE EXCEPTION '0272 isolated actor retirement incomplete'; END IF;
  cycle:=pg_temp.due_org_0272(a.org_id);
  SELECT * INTO STRICT purged FROM app_private.finalize_organization_purge_v1(a.org_id,cycle);
  IF purged.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.org_id)
    OR other_history IS DISTINCT FROM (SELECT history FROM other_history_0272)
    OR account_receipts IS DISTINCT FROM (
      SELECT jsonb_build_array(to_jsonb(w),to_jsonb(m),to_jsonb(g))
      FROM app_private.personal_workspace_purge_completions_v1 w
      JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
      JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
      WHERE deletion_request_id=a.cycle
    )
  THEN RAISE EXCEPTION '0272 no-report organization purge changed another history'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(a.org_id,cycle);
  IF purged IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0272 no-report purge replay changed data'; END IF;
END
$retirement$;
ROLLBACK TO no_reports_0272;
DO $restore_first$
BEGIN
  IF pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM schema_before_0272)
    OR pg_get_functiondef('app_private.protect_membership_history_v1()'::regprocedure)
      IS DISTINCT FROM (SELECT history_guard FROM schema_before_0272)
    OR NOT (SELECT attnotnull FROM pg_attribute WHERE attrelid='app_data.organization_memberships'::regclass AND attname='app_user_id')
  THEN RAISE EXCEPTION '0272 first temporary representation did not fully roll back'; END IF;
END
$restore_first$;

-- A real release from the other organization's project is the discriminating
-- case. Keep the member and capability IDs intact through account expiry.
CREATE TEMP TABLE release_scope_0272 AS
SELECT a.app_user_id,a.other_id,p.project_id,p.project_membership_id,gen_random_uuid() AS request_id
FROM actor_0226 a JOIN project_assignments_0226 p ON p.organization_workspace_id=a.second_org_id
  AND p.assignee_app_user_id=a.app_user_id;
SELECT app_private.configure_project_reporting_time_zone_v1(gen_random_uuid(),other_id,project_id,0,'UTC',clock_timestamp())
FROM release_scope_0272;
INSERT INTO app_data.management_report_capability_grants(capability_grant_id,project_membership_id,capability_id,active_from_utc)
SELECT gen_random_uuid(),project_membership_id,'release_management_reports',now()-interval '1 hour' FROM release_scope_0272;
DO $publish$
DECLARE a record; receipt jsonb;
BEGIN
  SELECT * INTO STRICT a FROM release_scope_0272;
  receipt:=app_private.release_management_channel_week_v2(a.request_id,a.app_user_id,a.project_id);
  IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
  THEN RAISE EXCEPTION '0272 channel publication control did not approve baseline'; END IF;
END
$publish$;
SELECT pg_temp.expire_members_0272();
CREATE TEMP TABLE due_report_org_0272 AS
SELECT a.second_org_id,pg_temp.due_org_0272(a.second_org_id) AS cycle FROM actor_0226 a;
CREATE TEMP TABLE report_before_0272 AS SELECT pg_temp.fixture_database_state() AS state;

SAVEPOINT report_member_0272;
SELECT pg_temp.detach_members_0272();
DO $report_reference$
DECLARE
  a record; org record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT org FROM due_report_org_0272;
  IF NOT EXISTS (SELECT FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id)
      WHERE table_name='management_channel_week_v2_releases' AND column_name='requested_by_app_user_id' AND reference_count=1)
  THEN RAISE EXCEPTION '0272 report still needed an independent original account reference'; END IF;
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org.second_org_id,org.cycle);
    RAISE EXCEPTION '0272 report provenance dependency was not enforced';
  EXCEPTION WHEN object_not_in_prerequisite_state THEN
    IF SQLERRM<>'organization purge report provenance mismatch' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0272 rejected organization purge left partial changes'; END IF;
END
$report_reference$;
ROLLBACK TO report_member_0272;

DO $control$
DECLARE org record; completed record;
BEGIN
  SELECT * INTO STRICT org FROM due_report_org_0272;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM report_before_0272)
  THEN RAISE EXCEPTION '0272 report representation did not fully roll back'; END IF;
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(org.second_org_id,org.cycle);
  IF completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_private.management_channel_week_v2_releases
      WHERE release_request_id=(SELECT request_id FROM release_scope_0272))
    OR pg_get_functiondef('app_private.protect_membership_history_v1()'::regprocedure)
      IS DISTINCT FROM (SELECT history_guard FROM schema_before_0272)
    OR NOT (SELECT attnotnull FROM pg_attribute WHERE attrelid='app_data.organization_memberships'::regclass AND attname='app_user_id')
  THEN RAISE EXCEPTION '0272 ordinary organization purge control or schema rollback failed'; END IF;
END
$control$;
ROLLBACK;
