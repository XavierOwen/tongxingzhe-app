\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?check_0222_workspace}
CREATE TEMP TABLE actor_0221 AS SELECT * FROM public.fixture_0222_workspace;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0223_due_personal_workspace'
    OR pg_temp.fixture_database_state()-ARRAY['app_private.personal_definition_delete_keys_v1',
      'app_private.personal_workspace_purge_completions_v1'] IS DISTINCT FROM (SELECT saved FROM actor_0221)
  THEN RAISE EXCEPTION '0223 changed old data'; END IF;
END
$upgrade$;
\else
\if :{?seed_0222_workspace}
\set subject_0222 'upgrade-0223'
\else
\set subject_0222 'fresh-0223'
\endif
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0223_personal_definitions.sql

DO $setup$
DECLARE a record; r record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  PERFORM app_data.save_personal_action_plan(a.app_user_id,a.workspace_id,a.project_id,0,3,'UTC',1,'p1',now());
  PERFORM app_data.save_personal_action_reminder(a.app_user_id,a.workspace_id,a.project_id,0,400,'r1',now());
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(a.app_user_id,'d1',1,'draft.upsert.v1','dev','private',0,
    jsonb_build_object('draftId','private','workspaceId',a.workspace_id,'projectId',a.project_id,
      'questionnaireVersionId',a.questionnaire_version_id,'answers','[]'::jsonb,
      'createdAtUtc','2030-01-08T18:00:00Z','updatedAtUtc','2030-01-08T18:00:00Z'));
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0223 draft seed failed %',r; END IF;
  PERFORM app_data.create_personal_project_context('https://synthetic-0221.example.test',a.subject,'Extra project');
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$setup$;

\if :{?seed_0222_workspace}
DO $old$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0222_due_personal_contact_history'
    OR NOT EXISTS (SELECT FROM app_data.read_published_questionnaire(
      a.app_user_id,a.workspace_id,a.project_id,a.questionnaire_version_id))
  THEN RAISE EXCEPTION '0223 expected readable 0222 definition'; END IF;
END
$old$;
CREATE TABLE public.fixture_0222_workspace AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0221 a;
COMMIT;
\quit
\endif
\endif

DO $pending$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF (SELECT count(*) FROM app_data.projects WHERE workspace_id=a.workspace_id)<>2
    OR NOT EXISTS (SELECT FROM app_data.questionnaire_metrics WHERE project_id=a.project_id)
    OR NOT EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.read_published_questionnaire(a.app_user_id,a.workspace_id,a.project_id,a.questionnaire_version_id))
    OR has_function_privilege('tongxingzhe_runtime','app_private.purge_due_personal_workspace_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.personal_definition_delete_keys_v1','SELECT,INSERT,UPDATE,DELETE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.personal_workspace_purge_completions_v1','SELECT,INSERT,UPDATE,DELETE')
  THEN RAISE EXCEPTION '0223 fixture coverage or authorization'; END IF;
  BEGIN
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0223 early purge';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account history contribution unlink not due' THEN RAISE; END IF; END;
  BEGIN
    DELETE FROM app_data.questionnaire_versions WHERE questionnaire_version_id=a.questionnaire_version_id;
    RAISE EXCEPTION '0223 unprivileged deletion';
  EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
END
$pending$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0221);
SET LOCAL session_replication_role=origin;

CREATE FUNCTION pg_temp.fail_0223() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0223',MESSAGE='synthetic workspace receipt fault'; END $$;
CREATE TRIGGER fail_0223 BEFORE INSERT ON app_private.personal_workspace_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0223();
DO $rollback$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    INSERT INTO app_private.personal_target_pii_export_events VALUES (
      gen_random_uuid(),a.app_user_id,a.workspace_id,'personal_promotion_target_pii_export_v1',
      'password',now(),'prepared',0,179,now());
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0223 orphaned a zero-target export';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO app_data.promotion_targets(promotion_target_id,workspace_id,target_type,display_name,created_by_app_user_id)
    VALUES(gen_random_uuid(),a.workspace_id,'person','Synthetic unresolved dependency',
      (SELECT app_user_id FROM app_data.contacts WHERE contact_id=a.subject||'-owner-contact'));
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0223 removed a target created by a different actor';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF; END;
  BEGIN
    UPDATE app_data.questionnaire_drafts SET source_questionnaire_version_id=(
      SELECT v.questionnaire_version_id FROM app_data.projects p JOIN app_data.questionnaire_versions v USING(project_id)
      WHERE p.workspace_id=a.workspace_id AND p.project_id<>a.project_id)
    WHERE project_id=a.project_id AND status='draft';
    IF NOT FOUND THEN RAISE EXCEPTION '0223 no open draft for mismatch control'; END IF;
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0223 accepted a cross-project source';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal questionnaire scope inconsistent' THEN RAISE; END IF; END;
  BEGIN
    PERFORM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0223 missed late fault';
  EXCEPTION WHEN SQLSTATE 'P0223' THEN NULL; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0223 partial cleanup'; END IF;
END
$rollback$;
DROP TRIGGER fail_0223 ON app_private.personal_workspace_purge_completions_v1;

DO $check$
DECLARE a record; before_purge jsonb := pg_temp.fixture_database_state(); after_purge jsonb; first_result record; replay record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SELECT * INTO STRICT first_result FROM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
  after_purge := pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
  BEGIN
    PERFORM app_data.bootstrap_personal_context('https://synthetic-0221.example.test',a.subject);
    RAISE EXCEPTION '0223 recreated personal workspace';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  IF first_result IS DISTINCT FROM replay OR replay.deletion_request_id IS DISTINCT FROM a.cycle
    OR pg_temp.fixture_database_state() IS DISTINCT FROM after_purge
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.projects WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.user_current_projects WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_definition_delete_keys_v1)
    OR EXISTS (SELECT FROM app_data.questionnaire_versions WHERE project_id=a.project_id)
    OR EXISTS (SELECT FROM app_data.questionnaire_metrics WHERE project_id=a.project_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id=a.subject||'-owner-contact')
    OR NOT EXISTS (SELECT FROM app_data.external_identities WHERE app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
    OR before_purge->'app_private.organization_historical_contact_copies_v1' IS DISTINCT FROM
        after_purge->'app_private.organization_historical_contact_copies_v1'
    OR before_purge->'app_data.organization_memberships' IS DISTINCT FROM after_purge->'app_data.organization_memberships'
  THEN RAISE EXCEPTION '0223 scope or replay'; END IF;
END
$check$;
ROLLBACK;
