\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?check_0224_claims}
CREATE TEMP TABLE actor_0225 AS SELECT * FROM public.fixture_0224_claims;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0225_unlink_due_account_governance_claims'
    OR pg_temp.fixture_database_state()-'app_private.account_governance_unlink_completions_v1'
      IS DISTINCT FROM (SELECT saved FROM actor_0225)
  THEN RAISE EXCEPTION '0225 changed historical data'; END IF;
END
$upgrade$;
\else
\if :{?seed_0224_claims}
\set subject_0225 'upgrade-0225'
\else
\set subject_0225 'fresh-0225'
\endif
\ir shared/seed_0225_governance_claims.sql
ALTER TABLE actor_0225 ADD COLUMN old_cycle uuid DEFAULT gen_random_uuid();
DO $cycles$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0225;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.old_cycle);
  PERFORM app_private.restore_account_v1(a.app_user_id,gen_random_uuid(),a.old_cycle);
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$cycles$;
\if :{?seed_0224_claims}
DO $old$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0224_due_personal_targets'
  THEN RAISE EXCEPTION '0225 requires populated 0224'; END IF;
END
$old$;
CREATE TABLE public.fixture_0224_claims AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0225 a;
COMMIT;
\quit
\endif
\endif

DO $pending$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0225;
  IF has_function_privilege('tongxingzhe_runtime','app_private.unlink_due_account_governance_claims_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_governance_unlink_completions_v1','SELECT,INSERT,UPDATE,DELETE')
    OR NOT EXISTS (SELECT FROM pg_proc p
      WHERE p.oid='app_private.unlink_due_account_governance_claims_v1(uuid,uuid)'::regprocedure
        AND p.prosecdef AND p.provolatile='v' AND p.proconfig=ARRAY['search_path=pg_catalog']
        AND p.proowner=(SELECT proowner FROM pg_proc WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure))
  THEN RAISE EXCEPTION '0225 privilege drift'; END IF;
  BEGIN
    PERFORM app_private.unlink_due_account_governance_claims_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0225 accepted an early request';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry not due' THEN RAISE; END IF; END;
  BEGIN
    PERFORM app_private.unlink_due_account_governance_claims_v1(a.app_user_id,a.old_cycle);
    RAISE EXCEPTION '0225 accepted a restored cycle';
  EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0225 rejected call changed data'; END IF;
END
$pending$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0225);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0225);
SET LOCAL session_replication_role=origin;

CREATE FUNCTION pg_temp.fail_0225() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0225',MESSAGE='synthetic governance receipt fault'; END $$;
CREATE TRIGGER fail_0225 BEFORE INSERT ON app_private.account_governance_unlink_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0225();
DO $rollback$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0225;
  BEGIN
    PERFORM app_private.unlink_due_account_governance_claims_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0225 missed late fault';
  EXCEPTION WHEN SQLSTATE 'P0225' THEN NULL; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0225 partial unlink'; END IF;
END
$rollback$;
DROP TRIGGER fail_0225 ON app_private.account_governance_unlink_completions_v1;

DO $verify$
DECLARE
  a record;
  expected jsonb := pg_temp.fixture_database_state();
  after_unlink jsonb;
  item record;
  new_rows jsonb;
  column_name text;
  first_result record;
  replay record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0225;
  -- Modify only the expected actor fields in a full database snapshot.
  -- Both invitation roles must be exercised, even in different organizations.
  FOR item IN SELECT * FROM (VALUES
    ('app_private.organization_creation_request_claims','actor_app_user_id'),
    ('app_private.organization_directed_account_invitation_request_claims','inviter_app_user_id'),
    ('app_private.organization_directed_account_invitation_request_claims','target_app_user_id'),
    ('app_private.organization_owner_transfer_request_claims','actor_app_user_id'),
    ('app_private.organization_membership_self_leave_request_claims','actor_app_user_id'),
    ('app_private.organization_shareable_join_link_request_claims','creator_app_user_id'),
    ('app_private.organization_shareable_join_application_request_claims','applicant_app_user_id'),
    ('app_private.organization_project_membership_assignment_request_claims','actor_app_user_id'),
    ('app_private.organization_deletion_request_claims','actor_app_user_id'),
    ('app_private.organization_deletion_restore_claims','actor_app_user_id')
  ) scope(relation_name,actor_column) LOOP
    column_name := item.actor_column;
    SELECT jsonb_agg(body ORDER BY body::text) INTO new_rows FROM (
      SELECT CASE WHEN entry->>column_name=a.app_user_id::text
        THEN jsonb_set(entry,ARRAY[column_name],'null'::jsonb) ELSE entry END AS body
      FROM jsonb_array_elements(expected->item.relation_name) AS e(entry)
    ) updated;
    IF new_rows IS NULL OR new_rows=expected->item.relation_name THEN
      RAISE EXCEPTION '0225 missing control %.%',item.relation_name,column_name;
    END IF;
    expected := jsonb_set(expected,ARRAY[item.relation_name],new_rows);
  END LOOP;

  SELECT * INTO STRICT first_result FROM app_private.unlink_due_account_governance_claims_v1(a.app_user_id,a.cycle);
  after_unlink := pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.unlink_due_account_governance_claims_v1(a.app_user_id,a.cycle);
  IF first_result IS DISTINCT FROM replay OR replay.deletion_request_id IS DISTINCT FROM a.cycle
    OR after_unlink IS DISTINCT FROM pg_temp.fixture_database_state()
    OR expected-'app_private.account_governance_unlink_completions_v1'
      IS DISTINCT FROM after_unlink-'app_private.account_governance_unlink_completions_v1'
    OR NOT EXISTS (SELECT FROM app_private.account_governance_unlink_completions_v1 c
      WHERE c.deletion_request_id=a.cycle AND c.unlinked_at_utc=first_result.unlinked_at_utc)
  THEN RAISE EXCEPTION '0225 incorrect scope or replay'; END IF;

  -- One UUID in two families must have acquired both distinct advisory locks.
  IF EXISTS (
    SELECT FROM app_private.organization_purge_requests_v1(a.org_id) r
    WHERE r.request_uuid=a.common_id AND r.lock_rank IN (1,5)
      AND NOT EXISTS (SELECT FROM pg_locks l WHERE l.pid=pg_backend_pid() AND l.granted AND l.locktype='advisory'
        AND l.objsubid=1 AND l.classid=((hashtextextended(r.lock_namespace||':'||a.common_id::text,0)>>32)&4294967295)::oid
        AND l.objid=(hashtextextended(r.lock_namespace||':'||a.common_id::text,0)&4294967295)::oid)
  ) OR (SELECT count(*) FROM app_private.organization_purge_requests_v1(a.org_id) r
    WHERE r.request_uuid=a.common_id AND r.lock_rank IN (1,5))<>2
  THEN RAISE EXCEPTION '0225 collided cross-family request identifiers'; END IF;
  BEGIN
    DELETE FROM app_private.account_governance_unlink_completions_v1 WHERE deletion_request_id=a.cycle;
    RAISE EXCEPTION '0225 mutable completion';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'promotion target audit is append-only' THEN RAISE; END IF; END;
END
$verify$;
ROLLBACK;
