\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
\if :{?seed_0216_sync_ids}
SET LOCAL fixture.sync_ids = 'seed';
CREATE TABLE public.fixture_0216_sync_ids (app_user_id uuid, workspace_id uuid, project_id uuid,
  questionnaire_version_id uuid, saved jsonb NOT NULL);
\elif :{?check_0216_sync_ids}
SET LOCAL fixture.sync_ids = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.sync_ids',true),'');
  prefix text := CASE WHEN history='' THEN '21790' ELSE '21780' END;
  actor record;
  scope jsonb;
  facts jsonb;
  draft jsonb;
  item record;
  r record;
  document jsonb;
  command_sql text;
  saved_state jsonb;
BEGIN
  IF history='check' THEN
    SELECT * INTO STRICT actor FROM public.fixture_0216_sync_ids;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0217_sync_document_id_types'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM actor.saved THEN RAISE EXCEPTION '0217 changed history'; END IF;
  ELSE
    IF history='seed' AND (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0216_contact_offset_equivalence'
      THEN RAISE EXCEPTION '0217 wrong baseline'; END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://sync-'||prefix||'.example.test','owner');
  END IF;
  scope := jsonb_build_object('workspaceId',actor.workspace_id,'projectId',actor.project_id);
  facts := scope||'{"occurredAtUtc":"2030-01-09T12:00:00Z","occurredTimeZone":"UTC","channel":"voice_call"}';
  draft := scope||jsonb_build_object('questionnaireVersionId',actor.questionnaire_version_id,'answers','[]'::jsonb,
    'createdAtUtc','2030-01-09T18:00:00Z','updatedAtUtc','2030-01-09T18:00:00Z');
  FOR item IN SELECT * FROM (VALUES
    (1,'apply_contact_attempt_submit','contact.attempt.submit.v1','attemptId',prefix||'1',0,facts),
    (2,'apply_contact_submit_v3','contact.submit.v1','contactId',prefix||'2',0,
      facts||jsonb_build_object('questionnaireVersionId',actor.questionnaire_version_id,'answers','[]'::jsonb,
        'location','{"kind":"not_applicable"}'::jsonb,'reachCount',1,'interestLevel',2,'sourceAttemptId',prefix||'1')),
    (3,'apply_contact_revise_v3','contact.revise.v1','contactId',prefix||'2',1,
      facts||'{"location":{"kind":"not_applicable"},"reachCount":3,"interestLevel":2,"answers":[],"reason":"Correct reach"}'),
    (4,'apply_contact_void_v3','contact.void.v1','contactId',prefix||'2',2,scope||'{"reason":"Withdraw"}'),
    (5,'apply_draft_upsert_v3','draft.upsert.v1','draftId',prefix||'3',0,draft),
    (6,'apply_draft_delete','draft.delete.v1','draftId',prefix||'3',1,scope)
  ) AS commands(step,writer,kind,field_name,identifier,base_revision,payload) ORDER BY step LOOP
    command_sql := format('SELECT * FROM app_data.%I($1,$2,1,$3,''d'',$4,$5,$6)',item.writer);
    document := item.payload||jsonb_build_object(item.field_name,item.identifier::integer);
    IF history='' THEN
      saved_state := pg_temp.fixture_database_state();
      BEGIN
        EXECUTE command_sql INTO STRICT r USING actor.app_user_id,item.writer,item.kind,item.identifier,item.base_revision,document;
        RAISE EXCEPTION '0217 numeric ID accepted by %: %',item.writer,r;
      EXCEPTION WHEN invalid_parameter_value THEN NULL;
      END;
      document := item.payload||jsonb_build_object(item.field_name,item.identifier);
      IF item.step=2 THEN
        BEGIN
          EXECUTE command_sql INTO STRICT r USING actor.app_user_id,item.writer,item.kind,item.identifier,item.base_revision,
            document||jsonb_build_object('sourceAttemptId',(prefix||'1')::integer);
          RAISE EXCEPTION '0217 accepted numeric attempt reference';
        EXCEPTION WHEN invalid_parameter_value THEN NULL;
        END;
      END IF;
      IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0217 rejected ID left writes'; END IF;
    END IF;
    EXECUTE command_sql INTO STRICT r USING actor.app_user_id,item.writer,item.kind,item.identifier,item.base_revision,document;
    IF r.result_code IS DISTINCT FROM (CASE WHEN history='check' THEN 'duplicate' ELSE 'accepted' END)
      OR r.server_cursor IS DISTINCT FROM (SELECT server_cursor::text FROM app_data.processed_commands
        WHERE app_user_id=actor.app_user_id AND command_id=item.writer)
    THEN RAISE EXCEPTION '0217 unexpected result for %: %',item.writer,r; END IF;
  END LOOP;
  IF history='seed' THEN
    IF (SELECT count(*) FROM app_data.pull_sync_changes(actor.app_user_id,actor.workspace_id,actor.project_id,NULL,100)
      WHERE (change_type='contact.submitted' AND jsonb_typeof(typed_payload->'contactId')='number')
        OR (change_type='draft.upserted' AND jsonb_typeof(typed_payload->'draftId')='number')) <> 2
    THEN RAISE EXCEPTION '0217 expected numeric IDs on the old feed'; END IF;
    INSERT INTO public.fixture_0216_sync_ids VALUES (actor.app_user_id,actor.workspace_id,actor.project_id,
      actor.questionnaire_version_id,pg_temp.fixture_database_state());
  ELSIF history='check' THEN
    IF pg_temp.fixture_database_state() IS DISTINCT FROM actor.saved THEN RAISE EXCEPTION '0217 replay changed rows'; END IF;
  END IF;
END
$fixture$;

\if :{?seed_0216_sync_ids}
COMMIT;
\else
ROLLBACK;
\endif
