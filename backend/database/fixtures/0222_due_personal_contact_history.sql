\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
\if :{?check_0221_history}
CREATE TEMP TABLE actor_0221 AS SELECT * FROM public.fixture_0221_history;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0222_due_personal_contact_history'
    OR pg_temp.fixture_database_state() - ARRAY['app_private.account_location_delete_keys_v1',
        'app_private.account_contact_purge_completions_v1'] IS DISTINCT FROM (SELECT saved FROM actor_0221)
  THEN RAISE EXCEPTION '0222 changed old history'; END IF;
END
$upgrade$;
\else
\if :{?seed_0221_history}
\set subject_0222 'history-0222'
\else
\set subject_0222 'fresh-0222'
\endif
\ir shared/seed_0222_contact_history.sql
-- A native fact owned by the organization, authored by the same user.
INSERT INTO app_data.questionnaire_versions(project_id,version_number,status,is_current)
SELECT project_id,1,'published',true FROM project_0222;
INSERT INTO app_data.contacts(contact_id,app_user_id,workspace_id,project_id,questionnaire_version_id,
  occurred_at_utc,occurred_time_zone,channel,location_kind,reach_count,interest_level)
SELECT a.subject||'-organization',a.app_user_id,p.organization_workspace_id,p.project_id,v.questionnaire_version_id,
  now(),'UTC','voice_call','not_applicable',1,2
FROM actor_0221 a CROSS JOIN project_0222 p JOIN app_data.questionnaire_versions v ON v.project_id=p.project_id;
INSERT INTO app_data.processed_commands (app_user_id,command_id,protocol_version,command_type,device_id,
  aggregate_id,result_code,failure_code)
SELECT app_user_id,'unattributed',1,'contact.submit.v1','device',subject||'-contact','rejected','no_cursor'
FROM actor_0221;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0221;
\if :{?seed_0221_history}
DO $old$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0221_pending_account_contact_sync'
  THEN RAISE EXCEPTION '0222 wrong baseline'; END IF;
END
$old$;
CREATE TABLE public.fixture_0221_history AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0221 a;
COMMIT;
\quit
\endif
\endif

DO $pending$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF has_function_privilege('tongxingzhe_runtime','app_private.purge_due_personal_contact_history_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_location_delete_keys_v1','SELECT,INSERT,UPDATE,DELETE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_contact_purge_completions_v1','SELECT,INSERT,UPDATE,DELETE')
  THEN RAISE EXCEPTION '0222 runtime privileges'; END IF;
  BEGIN
    PERFORM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0222 early purge';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry not due' THEN RAISE; END IF; END;
END
$pending$;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0221);
SET LOCAL session_replication_role=origin;

DO $dependencies$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    PERFORM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0222 should require contribution unlink';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal contact dependencies remain' THEN RAISE; END IF; END;
  PERFORM app_private.unlink_due_account_history_contributions_v1(a.app_user_id,a.cycle);
  BEGIN
    INSERT INTO app_private.personal_merge_contact_keys_v1(contact_id) VALUES(a.subject||'-contact');
    PERFORM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0222 should preserve merge history';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal contact dependencies remain' THEN RAISE; END IF; END;
  BEGIN
    UPDATE app_data.warehouse_outbox SET project_id=(SELECT project_id FROM app_data.contacts
      WHERE contact_id=a.subject||'-organization') WHERE contact_id=a.subject||'-contact';
    PERFORM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0222 wrong outbox project';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal contact scope inconsistent' THEN RAISE; END IF; END;
  BEGIN
    DELETE FROM app_private.deidentified_location_anomaly_ids WHERE source_id IN
      (SELECT source_id FROM app_data.contact_location_provenance WHERE contact_id=a.subject||'-contact');
    RAISE EXCEPTION '0222 ordinary delete allowed';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'management report release history is immutable' THEN RAISE; END IF; END;
END
$dependencies$;

CREATE FUNCTION pg_temp.fail_0222() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0222',MESSAGE='synthetic receipt fault'; END $$;
CREATE TRIGGER fail_0222 BEFORE INSERT ON app_private.account_contact_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0222();
DO $rollback$
DECLARE saved jsonb := pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.purge_due_personal_contact_history_v1(app_user_id,cycle) FROM actor_0221;
    RAISE EXCEPTION '0222 missed late fault';
  EXCEPTION WHEN SQLSTATE 'P0222' THEN NULL; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0222 partial cleanup'; END IF;
END
$rollback$;
DROP TRIGGER fail_0222 ON app_private.account_contact_purge_completions_v1;

DO $check$
DECLARE
  a record;
  id text;
  sources uuid[];
  saved jsonb := pg_temp.fixture_database_state();
  after_purge jsonb;
  receipt record;
  replay record;
  late record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  id := a.subject||'-contact';
  sources := ARRAY(SELECT source_id FROM app_data.contact_location_provenance WHERE contact_id=id);
  IF cardinality(sources)<>2 OR (SELECT count(*) FROM app_private.deidentified_location_anomaly_ids WHERE source_id=ANY(sources))<>2
    OR NOT EXISTS (SELECT FROM app_data.contact_revision_conflicts WHERE contact_id=id)
    OR NOT EXISTS (SELECT FROM app_data.contact_attempts WHERE linked_contact_id=id)
  THEN RAISE EXCEPTION '0222 fixture did not cover expected history'; END IF;
  SELECT * INTO STRICT receipt FROM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
  after_purge := pg_temp.fixture_database_state();
  SELECT * INTO STRICT late FROM app_data.apply_contact_attempt_submit(
    a.app_user_id,'after-cleanup',1,'contact.attempt.submit.v1','device',a.subject||'-late',0,
    jsonb_build_object('attemptId',a.subject||'-late','workspaceId',a.workspace_id,'projectId',a.project_id,
      'occurredAtUtc','2030-01-08T17:00:00Z','occurredTimeZone','UTC','channel','voice_call'));
  IF late.result_code IS DISTINCT FROM 'forbidden' THEN RAISE EXCEPTION '0222 recreated attempt after purge'; END IF;
  SELECT * INTO STRICT replay FROM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
  IF receipt IS DISTINCT FROM replay OR receipt.deletion_request_id IS DISTINCT FROM a.cycle
    OR after_purge IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_data.contact_revisions WHERE contact_id=id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE contact_id=id)
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.contact_audit_events WHERE contact_id=id)
    OR EXISTS (SELECT FROM app_data.warehouse_outbox WHERE contact_id=id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND command_id<>'unattributed')
    OR NOT EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND command_id='unattributed')
    OR EXISTS (SELECT FROM app_private.deidentified_location_anomaly_ids WHERE source_id=ANY(sources))
    OR EXISTS (SELECT FROM app_private.account_location_delete_keys_v1)
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id=a.subject||'-owner-contact')
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id=a.subject||'-organization')
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
    OR saved->'app_private.organization_historical_contact_copies_v1' IS DISTINCT FROM
       after_purge->'app_private.organization_historical_contact_copies_v1'
    OR saved->'app_data.organization_memberships' IS DISTINCT FROM after_purge->'app_data.organization_memberships'
  THEN RAISE EXCEPTION '0222 contact purge changed scope or replay'; END IF;
END
$check$;
ROLLBACK;
