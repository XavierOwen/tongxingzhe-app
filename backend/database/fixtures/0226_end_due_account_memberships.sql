\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\if :{?check_0225_memberships}
CREATE TEMP TABLE actor_0226 AS SELECT * FROM public.fixture_0225_memberships;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
    OR pg_temp.fixture_database_state()-'app_private.account_membership_end_completions_v1'
      IS DISTINCT FROM (SELECT saved FROM actor_0226)
  THEN RAISE EXCEPTION '0226 changed old data'; END IF;
END
$upgrade$;
\else
\if :{?seed_0225_memberships}
\set subject_0226 'upgrade-0226'
\else
\set subject_0226 'fresh-0226'
\endif
\ir shared/seed_0226_memberships.sql
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0226;
\if :{?seed_0225_memberships}
DO $old$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0225_unlink_due_account_governance_claims'
  THEN RAISE EXCEPTION '0226 needs populated 0225'; END IF;
END
$old$;
CREATE TABLE public.fixture_0225_memberships AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0226 a;
COMMIT;
\quit
\endif
\endif

DO $pending$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF has_function_privilege('tongxingzhe_runtime','app_private.end_due_account_memberships_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_membership_end_completions_v1','SELECT,INSERT,UPDATE,DELETE')
    OR (SELECT count(*) FROM app_data.organization_memberships m
      WHERE m.app_user_id=a.app_user_id AND m.inactive_from_utc IS NULL)<>2
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN app_data.project_memberships p USING(organization_membership_id)
      JOIN app_data.management_report_capability_grants g USING(project_membership_id)
      WHERE m.app_user_id=a.app_user_id AND g.inactive_from_utc IS NOT NULL)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN app_data.project_memberships p USING(organization_membership_id)
      JOIN app_data.management_report_capability_grants g USING(project_membership_id)
      WHERE m.app_user_id=a.other_id AND g.inactive_from_utc IS NULL)
  THEN RAISE EXCEPTION '0226 incomplete membership coverage or ACL'; END IF;
  BEGIN
    PERFORM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0226 early close';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry not due' THEN RAISE; END IF; END;
END
$pending$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0226);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0226);
SET LOCAL session_replication_role=origin;

DO $negative$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  BEGIN
    UPDATE app_data.management_report_capability_grants g SET inactive_from_utc=now()+interval '1 day'
    FROM app_data.project_memberships p JOIN app_data.organization_memberships m USING(organization_membership_id)
    WHERE g.project_membership_id=p.project_membership_id AND m.app_user_id=a.app_user_id AND g.inactive_from_utc IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION '0226 missing grant'; END IF;
    PERFORM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0226 shortened a fixed period';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'membership end requires open current periods' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO app_data.management_report_capability_grants
      (capability_grant_id,project_membership_id,capability_id,active_from_utc,inactive_from_utc)
    SELECT gen_random_uuid(),p.project_membership_id,'export_management_reports',now()+interval '1 day',NULL
    FROM app_data.project_memberships p JOIN app_data.organization_memberships m USING(organization_membership_id)
    WHERE m.app_user_id=a.app_user_id AND p.inactive_from_utc IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION '0226 missing future period'; END IF;
    PERFORM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0226 closed an unstarted period';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'membership end requires open current periods' THEN RAISE; END IF; END;
  BEGIN
    UPDATE app_data.app_users SET status='deletion_pending' WHERE app_user_id=a.other_id;
    PERFORM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0226 approved missing active owner';
  EXCEPTION WHEN SQLSTATE '23514' THEN IF SQLERRM<>'organization must retain an active owner' THEN RAISE; END IF; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0226 partial negative result'; END IF;
END
$negative$;

CREATE FUNCTION pg_temp.fail_0226() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0226', MESSAGE='synthetic membership receipt fault'; END $$;
CREATE TRIGGER fail_0226 BEFORE INSERT ON app_private.account_membership_end_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0226();
DO $rollback$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  BEGIN
    PERFORM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0226 missed late fault';
  EXCEPTION WHEN SQLSTATE 'P0226' THEN NULL; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0226 late failure changed data'; END IF;
END
$rollback$;
DROP TRIGGER fail_0226 ON app_private.account_membership_end_completions_v1;

DO $success$
DECLARE
  a record;
  expected jsonb;
  actual jsonb;
  first_result record;
  replay record;
  members uuid[];
  project_members uuid[];
  relation_name text;
  updated_rows jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  members := ARRAY(SELECT organization_membership_id FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id);
  project_members := ARRAY(SELECT project_membership_id FROM app_data.project_memberships WHERE organization_membership_id=ANY(members));

  -- Capture just the expected claim changes in a rolled-back subtransaction.
  BEGIN
    PERFORM app_private.unlink_due_account_governance_claims_v1(a.app_user_id,a.cycle);
    expected := pg_temp.fixture_database_state()-'app_private.account_governance_unlink_completions_v1';
    RAISE EXCEPTION USING ERRCODE='P0226';
  EXCEPTION WHEN SQLSTATE 'P0226' THEN NULL; END;
  FOREACH relation_name IN ARRAY ARRAY['app_data.organization_memberships','app_data.organization_owner_assignments',
    'app_data.project_memberships','app_data.management_report_capability_grants'] LOOP
    SELECT jsonb_agg(body ORDER BY body::text) INTO updated_rows FROM (
      SELECT CASE WHEN entry->>'inactive_from_utc' IS NULL AND
        (CASE WHEN relation_name='app_data.management_report_capability_grants'
          THEN (entry->>'project_membership_id')::uuid=ANY(project_members)
          ELSE (entry->>'organization_membership_id')::uuid=ANY(members) END)
        THEN jsonb_set(entry,'{inactive_from_utc}',to_jsonb(transaction_timestamp())) ELSE entry END AS body
      FROM jsonb_array_elements(expected->relation_name) AS rows(entry)
    ) adjusted;
    IF updated_rows IS NULL OR updated_rows=expected->relation_name THEN
      RAISE EXCEPTION '0226 missing open control for %',relation_name;
    END IF;
    expected := jsonb_set(expected,ARRAY[relation_name],updated_rows);
  END LOOP;

  SELECT * INTO STRICT first_result FROM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
  actual := pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
  IF first_result IS DISTINCT FROM replay OR replay.deletion_request_id IS DISTINCT FROM a.cycle
    OR replay.ended_at_utc IS DISTINCT FROM transaction_timestamp()
    OR actual IS DISTINCT FROM pg_temp.fixture_database_state()
    OR actual-ARRAY['app_private.account_governance_unlink_completions_v1','app_private.account_membership_end_completions_v1']
      IS DISTINCT FROM expected-'app_private.account_membership_end_completions_v1'
    OR NOT EXISTS (SELECT FROM app_private.account_governance_unlink_completions_v1 WHERE deletion_request_id=a.cycle)
    OR NOT EXISTS (SELECT FROM app_private.account_membership_end_completions_v1
      WHERE deletion_request_id=a.cycle AND ended_at_utc=transaction_timestamp())
  THEN RAISE EXCEPTION '0226 scope, cutoff or replay'; END IF;
END
$success$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
