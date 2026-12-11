\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0202_measurement_history}
SET LOCAL fixture.measurement_history = 'seed';
CREATE TABLE public.fixture_0202_measurement_history (
  actor_id uuid NOT NULL, submitted jsonb NOT NULL, original_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0202_measurement_history}
SET LOCAL fixture.measurement_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.measurement_history', true), '');
  actor record;
  owner_id uuid;
  original jsonb;
  payload jsonb;
  saved_state jsonb;
  original_cursor text;
  example jsonb;
  result_row record;
  constraint_name text;
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.submitted, h.original_cursor, h.business_state INTO STRICT owner_id, original, original_cursor, saved_state
    FROM public.fixture_0202_measurement_history h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0203_contact_revision_numeric_fields'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0203 changed historical rows or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0202_contact_occurrence_instants' THEN
      RAISE EXCEPTION 'measurement history requires the 0202 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-measurements-0203.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    original := jsonb_build_object(
      'contactId', 'measure-legacy', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'video_call',
      'location', jsonb_build_object('kind', 'not_applicable'), 'reachCount', '002', 'interestLevel', '4',
      'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
  END IF;
  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, 'measure-legacy-submit', 1, 'contact.submit.v1', 'device', 'measure-legacy', 0, original
    );
    IF history = 'seed' THEN
      IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
        SELECT 1 FROM app_data.contacts WHERE contact_id = 'measure-legacy' AND reach_count = 2 AND interest_level = 4
      ) THEN RAISE EXCEPTION '0202 legacy seed failed'; END IF;
      INSERT INTO public.fixture_0202_measurement_history VALUES (
        owner_id, original, result_row.server_cursor, pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
    IF result_row.result_code IS DISTINCT FROM 'duplicate' OR result_row.server_cursor IS DISTINCT FROM original_cursor
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0203 replay changed rows'; END IF;
    payload := original || '{"reason":"Correct channel","channel":"voice_call"}';
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'measure-channel', 1, 'contact.revise.v1', 'device', 'measure-legacy', 1, payload
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0203 blocked unrelated edit'; END IF;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'measure-repair', 1, 'contact.revise.v1', 'device', 'measure-legacy', 2,
        payload || '{"reason":"Correct reach","reachCount":"3"}'
      );
      RAISE EXCEPTION '0203 allowed a changed text value';
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS constraint_name = CONSTRAINT_NAME;
      IF constraint_name IS DISTINCT FROM 'contact_revision_numeric_measurements' THEN RAISE; END IF;
    END;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'measure-repair', 1, 'contact.revise.v1', 'device', 'measure-legacy', 2,
      payload || '{"reason":"Correct reach","reachCount":3}'
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0203 blocked partial repair'; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_void_v3(
      owner_id, 'measure-void', 1, 'contact.void.v1', 'device', 'measure-legacy', 3,
      jsonb_build_object('contactId', 'measure-legacy', 'workspaceId', original->'workspaceId',
        'projectId', original->'projectId', 'reason', 'Withdraw contact')
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions WHERE contact_id = 'measure-legacy' AND revision_number = 4
        AND snapshot->'reachCount' = '3'::jsonb AND snapshot->'interestLevel' = '"4"'::jsonb
    ) THEN RAISE EXCEPTION '0203 blocked void or rewrote historical measurements'; END IF;
  END IF;

  payload := original || '{"contactId":"measure-base","reachCount":1,"interestLevel":2}';
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
    owner_id, 'measure-base-submit', 1, 'contact.submit.v1', 'device', 'measure-base', 0, payload
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0203 valid submit failed'; END IF;
  saved_state := pg_temp.fixture_database_state();
  FOREACH example IN ARRAY ARRAY['{"reachCount":"2"}'::jsonb, '{"interestLevel":"0"}'::jsonb] LOOP
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
        owner_id, 'measure-new', 1, 'contact.submit.v1', 'device', 'measure-new', 0,
        payload || example || '{"contactId":"measure-new"}'
      );
      RAISE EXCEPTION '0203 accepted text measurement on submit: %', result_row;
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS constraint_name = CONSTRAINT_NAME;
      IF constraint_name IS DISTINCT FROM 'contact_revision_numeric_measurements' THEN RAISE; END IF;
    END;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'measure-correct', 1, 'contact.revise.v1', 'device', 'measure-base', 1,
        payload || example || '{"reason":"Correct measurements"}'
      );
      RAISE EXCEPTION '0203 accepted text measurement on correction: %', result_row;
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS constraint_name = CONSTRAINT_NAME;
      IF constraint_name IS DISTINCT FROM 'contact_revision_numeric_measurements' THEN RAISE; END IF;
    END;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0203 rejected edits left writes'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    owner_id, 'measure-correct', 1, 'contact.revise.v1', 'device', 'measure-base', 1,
    payload || '{"reachCount":2,"interestLevel":0,"reason":"Correct measurements"}'
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_revisions WHERE contact_id = 'measure-base' AND revision_number = 2
      AND snapshot->'reachCount' = '2'::jsonb AND snapshot->'interestLevel' = '0'::jsonb
  ) THEN RAISE EXCEPTION '0203 valid numeric edit failed'; END IF;
END
$fixture$;

\if :{?seed_0202_measurement_history}
COMMIT;
\else
ROLLBACK;
\endif
