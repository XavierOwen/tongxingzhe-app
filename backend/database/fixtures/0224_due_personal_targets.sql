\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?check_0223_targets}
CREATE TEMP TABLE actor_0221 AS SELECT * FROM public.fixture_0223_targets;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0224_due_personal_targets'
    OR pg_temp.fixture_database_state()-'app_private.account_target_delete_keys_v1'
      IS DISTINCT FROM (SELECT saved FROM actor_0221)
  THEN RAISE EXCEPTION '0224 changed historical data'; END IF;
END
$upgrade$;
\else
\if :{?seed_0223_targets}
\set subject_0222 'upgrade-0224'
\else
\set subject_0222 'fresh-0224'
\endif
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0224_targets.sql
DO $setup$
DECLARE a record; other_actor record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SELECT * INTO STRICT other_actor FROM owner_0222;
  PERFORM app_data.create_promotion_target(other_actor.app_user_id,other_actor.workspace_id,
    other_actor.project_id,'person','Other owner',NULL,NULL,a.subject||'-0224-person');
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$setup$;
\if :{?seed_0223_targets}
DO $old$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0223_due_personal_workspace'
  THEN RAISE EXCEPTION '0224 requires populated 0223'; END IF;
END
$old$;
CREATE TABLE public.fixture_0223_targets AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0221 a;
\endif
\endif

SAVEPOINT before_deadline;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0221);
SET LOCAL session_replication_role=origin;

\if :{?seed_0223_targets}
DO $old$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0223 unexpectedly processed personal targets';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF; END;
END
$old$;
ROLLBACK TO before_deadline;
COMMIT;
\quit
\endif

DO $checks$
DECLARE
  a record;
  other_user uuid;
  other_project uuid;
  person_id uuid;
  saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SELECT app_user_id,project_id INTO STRICT other_user,other_project FROM app_data.contacts WHERE contact_id=a.subject||'-owner-contact';
  SELECT promotion_target_id INTO STRICT person_id FROM app_data.promotion_targets
    WHERE workspace_id=a.workspace_id AND target_type='person';
  IF (SELECT count(*) FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)<>2
    OR NOT EXISTS (SELECT FROM app_data.contact_target_links WHERE promotion_target_id=person_id)
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_institution_relationships WHERE person_target_id=person_id)
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_relationship_conflicts JOIN
      app_data.promotion_target_relationship_conflict_resolutions USING(conflict_id) WHERE promotion_target_id=person_id)
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_retention_events WHERE promotion_target_id=person_id)
    OR has_function_privilege('tongxingzhe_runtime','app_private.purge_due_personal_workspace_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_target_delete_keys_v1','SELECT,INSERT,UPDATE,DELETE')
  THEN RAISE EXCEPTION '0224 invalid coverage or authorization'; END IF;

  -- A key for the same request text under another actor cannot authorize it.
  BEGIN
    INSERT INTO app_private.account_target_delete_keys_v1
      VALUES(pg_current_xact_id(),pg_backend_pid(),'app_data.promotion_target_creation_requests'::regclass,
        jsonb_build_array(other_user,a.subject||'-0224-person'));
    DELETE FROM app_data.promotion_target_creation_requests WHERE promotion_target_id=person_id;
    RAISE EXCEPTION '0224 accepted partial key';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'promotion target audit is append-only' THEN RAISE; END IF; END;
  BEGIN
    UPDATE app_data.promotion_target_assignments SET assigned_by_app_user_id=other_user WHERE promotion_target_id=person_id;
    IF NOT FOUND THEN RAISE EXCEPTION '0224 missing assignment'; END IF;
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0224 discarded another actor assignment';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal target scope inconsistent' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO app_data.promotion_target_project_relationships(promotion_target_id,project_id,current_stage,established_by_app_user_id)
    VALUES(person_id,other_project,0,a.app_user_id);
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0224 discarded another project relationship';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal target scope inconsistent' THEN RAISE; END IF; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0224 scope failures changed rows'; END IF;
END
$checks$;

CREATE FUNCTION pg_temp.fail_0224() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0224',MESSAGE='synthetic workspace receipt fault'; END $$;
CREATE TRIGGER fail_0224 BEFORE INSERT ON app_private.personal_workspace_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0224();
DO $rollback$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0224 missed late fault';
  EXCEPTION WHEN SQLSTATE 'P0224' THEN NULL; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0224 late failure changed data'; END IF;
END
$rollback$;
DROP TRIGGER fail_0224 ON app_private.personal_workspace_purge_completions_v1;

DO $success$
DECLARE a record; first_result record; replay record; after_purge jsonb; copies jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  copies := pg_temp.fixture_database_state()->'app_private.organization_historical_contact_copies_v1';
  SELECT * INTO STRICT first_result FROM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
  after_purge := pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
  IF first_result IS DISTINCT FROM replay OR replay.deletion_request_id IS DISTINCT FROM a.cycle
    OR after_purge IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_private.account_target_delete_keys_v1)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contact_target_links WHERE contact_id=a.subject||'-0224-contact')
    OR EXISTS (SELECT FROM app_data.promotion_target_relationship_revisions WHERE project_id=a.project_id)
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_creation_requests r JOIN app_data.contacts c
      ON c.app_user_id=r.actor_app_user_id WHERE r.request_id=a.subject||'-0224-person' AND c.contact_id=a.subject||'-owner-contact')
    OR copies IS DISTINCT FROM after_purge->'app_private.organization_historical_contact_copies_v1'
    OR NOT EXISTS (SELECT FROM app_data.external_identities WHERE app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
  THEN RAISE EXCEPTION '0224 incorrect workspace scope or replay'; END IF;
END
$success$;
ROLLBACK;
