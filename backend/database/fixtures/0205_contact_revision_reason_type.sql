\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0204_reason_type}
SET LOCAL fixture.reason_type_history = 'seed';
CREATE TABLE public.fixture_0204_reason_types (
  actor_id uuid NOT NULL, payload jsonb NOT NULL, correct_cursor text NOT NULL,
  void_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0204_reason_type}
SET LOCAL fixture.reason_type_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.reason_type_history', true), '');
  fixture_contact_id text := CASE WHEN history = '' THEN 'reason-type-fresh' ELSE 'reason-type-old' END;
  actor record;
  owner_id uuid;
  payload jsonb;
  identity_payload jsonb;
  answer record;
  correct_cursor text;
  void_cursor text;
  conflict_key uuid;
  saved_state jsonb;
  example record;
  bad_reason jsonb;
  actual_message text;
  call_writer text;
  old_reason constant jsonb := '{"item":2}';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.payload, h.correct_cursor, h.void_cursor, h.business_state
    INTO STRICT owner_id, payload, correct_cursor, void_cursor, saved_state FROM public.fixture_0204_reason_types h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0205_contact_revision_reason_type'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0205 changed historical data';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0204_contact_occurrence_zone_type' THEN RAISE EXCEPTION 'expected 0204 baseline'; END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-' || fixture_contact_id || '.example.test','owner');
    owner_id := actor.app_user_id;
    payload := jsonb_build_object('contactId',fixture_contact_id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
      'questionnaireVersionId',actor.questionnaire_version_id,'occurredAtUtc','2030-01-08T18:00:00Z',
      'occurredTimeZone','UTC','channel','voice_call','location','{"kind":"not_applicable"}'::jsonb,
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb);
  END IF;
  identity_payload := jsonb_build_object('contactId',payload->'contactId','workspaceId',payload->'workspaceId',
    'projectId',payload->'projectId');
  IF history <> 'check' THEN
    SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(owner_id,'reason-type-submit',1,
      'contact.submit.v1','a',fixture_contact_id,0,payload);
    IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0205 could not submit %',answer; END IF;
  END IF;
  IF history <> '' THEN
    SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(owner_id,'old-correct',1,
      'contact.revise.v1','a',fixture_contact_id,1,payload || jsonb_build_object('reachCount',2,'reason',old_reason));
    IF (history = 'seed' AND answer.result_code IS DISTINCT FROM 'accepted')
      OR (history = 'check' AND (answer.result_code IS DISTINCT FROM 'duplicate'
        OR answer.server_cursor IS DISTINCT FROM correct_cursor)) THEN RAISE EXCEPTION '0205 old correction %', answer; END IF;
    correct_cursor := answer.server_cursor;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_void_v3(owner_id,'old-void',1,
      'contact.void.v1','a',fixture_contact_id,2,identity_payload || '{"reason":[1]}'::jsonb);
    IF (history = 'seed' AND answer.result_code IS DISTINCT FROM 'accepted')
      OR (history = 'check' AND (answer.result_code IS DISTINCT FROM 'duplicate'
        OR answer.server_cursor IS DISTINCT FROM void_cursor)) THEN RAISE EXCEPTION '0205 old void %', answer; END IF;
    IF history = 'seed' THEN
      INSERT INTO public.fixture_0204_reason_types VALUES
        (owner_id,payload,correct_cursor,answer.server_cursor,pg_temp.fixture_database_state());
    ELSIF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0205 old replay left writes';
    END IF;
    RETURN;
  END IF;

  SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(owner_id,'type-current',1,
    'contact.revise.v1','a',fixture_contact_id,1,payload || '{"reachCount":2,"reason":"  Correct count  "}'::jsonb);
  IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_revisions WHERE contact_id=fixture_contact_id AND revision_number=2 AND reason='Correct count'
  ) THEN RAISE EXCEPTION '0205 valid current reason %',answer; END IF;

  SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(owner_id,'type-conflict',1,
    'contact.revise.v1','b',fixture_contact_id,1,payload || '{"reachCount":3,"reason":"Other count"}'::jsonb);
  IF answer.result_code IS DISTINCT FROM 'conflict' THEN RAISE EXCEPTION '0205 valid conflict %',answer; END IF;
  SELECT conflict_id INTO STRICT conflict_key FROM app_data.contact_revision_conflicts WHERE command_id='type-conflict';
  saved_state := pg_temp.fixture_database_state();

  FOR example IN SELECT * FROM (VALUES
    ('apply_contact_revise_v3','contact.revise.v1','type-edit',2,payload,'invalid contact revision payload'),
    ('apply_contact_revise_v3','contact.revise.v1','type-stale',1,payload || '{"reachCount":3}'::jsonb,'invalid contact revision payload'),
    ('apply_contact_void_v3','contact.void.v1','type-void',2,identity_payload,'invalid void payload'),
    ('apply_contact_conflict_resolution_v3','contact.resolve.v1','type-resolve',2,
      payload || jsonb_build_object('conflictId',conflict_key,'reachCount',3),'invalid contact revision payload')
  ) AS calls(writer,kind,command,base,payload,expected_message)
  LOOP
    call_writer := format('SELECT * FROM app_data.%I($1,$2,1,$3,''b'',$6,$4,$5)',example.writer);
    FOREACH bad_reason IN ARRAY ARRAY['{"item":2}'::jsonb,'[1]'::jsonb,'true'::jsonb,'12'::jsonb] LOOP
      actual_message := NULL;
      BEGIN
        EXECUTE call_writer INTO STRICT answer USING owner_id,example.command,example.kind,example.base,
          example.payload || jsonb_build_object('reason',bad_reason),fixture_contact_id;
      EXCEPTION WHEN invalid_parameter_value THEN
        GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
      END;
      IF actual_message IS DISTINCT FROM example.expected_message THEN
        RAISE EXCEPTION '0205 accepted or misclassified non-text reason in %: %',example.command,actual_message;
      END IF;
    END LOOP;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0205 rejection left writes'; END IF;
  SELECT * INTO STRICT answer FROM app_data.apply_contact_conflict_resolution_v3(owner_id,'type-resolve',1,
    'contact.resolve.v1','b',fixture_contact_id,2,payload || jsonb_build_object('conflictId',conflict_key,'reachCount',3,'reason','Resolved'));
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0205 valid resolution %',answer; END IF;
  SELECT * INTO STRICT answer FROM app_data.apply_contact_void_v3(owner_id,'type-void',1,
    'contact.void.v1','b',fixture_contact_id,3,identity_payload || '{"reason":"Withdrawn"}'::jsonb);
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0205 valid void %',answer; END IF;
END
$fixture$;

\if :{?seed_0204_reason_type}
COMMIT;
\else
ROLLBACK;
\endif
