\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
\if :{?check_0220_contacts}
CREATE TEMP TABLE actor_0221 AS SELECT * FROM public.fixture_0220_contacts;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0221_pending_account_contact_sync'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT saved FROM actor_0221)
  THEN RAISE EXCEPTION '0221 changed contact history or receipts'; END IF;
END
$upgrade$;
\else
\if :{?seed_0220_contacts}
\set subject_0221 'upgrade-0221'
\else
\set subject_0221 'fresh-0221'
\endif
\ir shared/seed_0221_pending_contacts.sql
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0221;
\if :{?seed_0220_contacts}
DO $old$
DECLARE a record; r record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SELECT * INTO STRICT r FROM app_data.apply_contact_attempt_submit(a.app_user_id,'late',1,'contact.attempt.submit.v1',
    'device','late-0221',0,jsonb_build_object('attemptId','late-0221','workspaceId',a.workspace_id,
    'projectId',a.project_id,'occurredAtUtc','2030-01-08T17:00:00Z','occurredTimeZone','UTC','channel','voice_call'));
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0220_due_account_drafts'
    OR r.result_code IS DISTINCT FROM 'accepted'
    OR NOT EXISTS (SELECT FROM app_data.read_contact_revision_conflict(
      a.app_user_id,a.workspace_id,a.project_id,a.subject||'-contact-stale'))
  THEN RAISE EXCEPTION '0221 wrong baseline'; END IF;
END
$old$;
CREATE TABLE public.fixture_0220_contacts AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0221 a;
COMMIT;
\quit
\endif
\endif

DO $pending$
DECLARE
  a record;
  item record;
  r record;
  original jsonb := pg_temp.fixture_database_state();
  payload jsonb;
  cursor_before uuid;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SELECT server_cursor INTO STRICT cursor_before FROM app_data.processed_commands
  WHERE app_user_id=a.app_user_id AND command_id=a.subject||'-contact-submit';
  SELECT snapshot INTO STRICT payload FROM app_data.contact_revisions
  WHERE contact_id=a.subject||'-contact' AND revision_number=1;
  IF EXISTS (SELECT FROM app_data.read_contact_revision_conflict(
    a.app_user_id,a.workspace_id,a.project_id,a.subject||'-contact-stale'))
  THEN RAISE EXCEPTION '0221 pending conflict still readable'; END IF;
  FOR item IN
    SELECT 'apply_contact_'||family.name||version.suffix AS writer,family.kind
    FROM (VALUES ('submit','submit'),('revise','revise'),('void','void'),('conflict_resolution','resolve')) family(name,kind)
    CROSS JOIN (VALUES (''),('_v2'),('_v3')) version(suffix)
    UNION ALL SELECT 'apply_contact_attempt_submit','attempt.submit'
  LOOP
    EXECUTE format('SELECT * FROM app_data.%I($1,$2,1,$3,''0221-device'',$4,1,$5)',item.writer)
      INTO STRICT r USING a.app_user_id,'pending-'||item.writer,'contact.'||item.kind||'.v1',a.subject||'-contact',payload;
    IF r.result_code IS DISTINCT FROM 'forbidden' OR r.server_cursor IS NOT NULL OR r.failure_code IS DISTINCT FROM 'project_forbidden'
    THEN RAISE EXCEPTION '0221 pending command % did not freeze: %',item.writer,r; END IF;
  END LOOP;
  SELECT * INTO STRICT r FROM app_data.apply_contact_submit_v3(
    a.app_user_id,a.subject||'-contact-submit',1,'contact.submit.v1','0221-device',a.subject||'-contact',0,payload);
  IF r.result_code IS DISTINCT FROM 'forbidden' OR r.server_cursor IS NOT NULL
    OR pg_temp.fixture_database_state() IS DISTINCT FROM original
  THEN RAISE EXCEPTION '0221 replay disclosed a pending receipt or changed data'; END IF;

  PERFORM app_private.restore_account_v1(a.app_user_id,gen_random_uuid(),a.cycle);
  SELECT * INTO STRICT r FROM app_data.apply_contact_submit_v3(
    a.app_user_id,a.subject||'-contact-submit',1,'contact.submit.v1','0221-device',a.subject||'-contact',0,payload);
  IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM cursor_before::text
    OR NOT EXISTS (SELECT FROM app_data.read_contact_revision_conflict(
      a.app_user_id,a.workspace_id,a.project_id,a.subject||'-contact-stale')
      WHERE conflict_payload->>'contactId'=a.subject||'-contact')
  THEN RAISE EXCEPTION '0221 restore lost original receipt or conflict'; END IF;
END
$pending$;
ROLLBACK;
