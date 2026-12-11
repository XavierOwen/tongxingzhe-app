\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0203_zone_history}
SET LOCAL fixture.zone_history = 'seed';
CREATE TABLE public.fixture_0203_zone_history (
  actor_id uuid NOT NULL, submitted jsonb NOT NULL, submit_cursor text NOT NULL,
  attempt jsonb NOT NULL, attempt_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0203_zone_history}
SET LOCAL fixture.zone_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.zone_history', true), '');
  actor record;
  owner_id uuid;
  original jsonb;
  attempt jsonb;
  payload jsonb;
  result_row record;
  submit_cursor text;
  attempt_cursor text;
  saved_state jsonb;
  example jsonb;
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
  bad_message constant text := 'contact occurrence time zone must be text';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.submitted, h.submit_cursor, h.attempt, h.attempt_cursor, h.business_state
    INTO STRICT owner_id, original, submit_cursor, attempt, attempt_cursor, saved_state
    FROM public.fixture_0203_zone_history h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0204_contact_occurrence_zone_type'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0204 changed historical rows or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0203_contact_revision_numeric_fields' THEN
      RAISE EXCEPTION 'zone history requires the 0203 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-zone-0204.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    original := jsonb_build_object(
      'contactId', 'zone-legacy', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 17, 'channel', 'voice_call',
      'location', jsonb_build_object('kind', 'not_applicable'), 'reachCount', 1, 'interestLevel', 2,
      'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
    attempt := jsonb_build_object(
      'attemptId', 'zone-legacy-attempt', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', jsonb_build_object('legacy', true),
      'channel', 'voice_call'
    );
  END IF;

  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, 'zone-legacy-submit', 1, 'contact.submit.v1', 'device', 'zone-legacy', 0, original
    );
    IF result_row.result_code IS DISTINCT FROM expected_write
      OR (history = 'check' AND result_row.server_cursor IS DISTINCT FROM submit_cursor) THEN
      RAISE EXCEPTION '0204 submit replay: %', result_row;
    END IF;
    submit_cursor := result_row.server_cursor;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_attempt_submit(
      owner_id, 'zone-legacy-attempt-submit', 1, 'contact.attempt.submit.v1', 'device', 'zone-legacy-attempt', 0, attempt
    );
    IF result_row.result_code IS DISTINCT FROM expected_write
      OR (history = 'check' AND result_row.server_cursor IS DISTINCT FROM attempt_cursor) THEN
      RAISE EXCEPTION '0204 attempt replay: %', result_row;
    END IF;
    attempt_cursor := result_row.server_cursor;
    IF history = 'seed' THEN
      INSERT INTO public.fixture_0203_zone_history VALUES (
        owner_id, original, submit_cursor, attempt, attempt_cursor, pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0204 replay left writes'; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'zone-unrelated-edit', 1, 'contact.revise.v1', 'device', 'zone-legacy', 1,
      original || '{"reason":"Correct channel","channel":"video_call"}'
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions WHERE contact_id = 'zone-legacy' AND revision_number = 2
        AND snapshot->'occurredTimeZone' = original->'occurredTimeZone'
    ) THEN RAISE EXCEPTION '0204 unrelated edit rewrote legacy zone'; END IF;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'zone-correction', 1, 'contact.revise.v1', 'device', 'zone-legacy', 2,
        original || '{"reason":"Change legacy zone","channel":"video_call","occurredTimeZone":18}'
      );
      RAISE EXCEPTION '0204 allowed a changed non-text legacy zone';
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'zone-correction', 1, 'contact.revise.v1', 'device', 'zone-legacy', 2,
      original || '{"reason":"Correct time zone","channel":"video_call","occurredTimeZone":"Etc/UTC"}'
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions WHERE contact_id = 'zone-legacy' AND revision_number = 3
        AND snapshot->'occurredTimeZone' = '"Etc/UTC"'::jsonb
    ) THEN RAISE EXCEPTION '0204 blocked legacy zone correction'; END IF;
  END IF;

  payload := original || '{"contactId":"zone-valid","occurredTimeZone":"US/Central"}';
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
    owner_id, 'zone-valid-submit', 1, 'contact.submit.v1', 'device', 'zone-valid', 0, payload
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_revisions WHERE contact_id = 'zone-valid' AND revision_number = 1
      AND snapshot->'occurredTimeZone' = '"US/Central"'::jsonb
  ) THEN RAISE EXCEPTION '0204 rejected arbitrary text zone alias'; END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH example IN ARRAY ARRAY['3'::jsonb, 'true'::jsonb, '{"legacy":true}'::jsonb, '["UTC"]'::jsonb] LOOP
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
        owner_id, 'zone-invalid-submit', 1, 'contact.submit.v1', 'device', 'zone-invalid', 0,
        payload || jsonb_build_object('contactId', 'zone-invalid', 'occurredTimeZone', example)
      );
      RAISE EXCEPTION '0204 accepted non-text zone on submit';
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_attempt_submit(
        owner_id, 'zone-invalid-attempt', 1, 'contact.attempt.submit.v1', 'device', 'zone-invalid-attempt', 0,
        jsonb_build_object('attemptId', 'zone-invalid-attempt', 'workspaceId', payload->'workspaceId',
          'projectId', payload->'projectId', 'occurredAtUtc', payload->'occurredAtUtc',
          'occurredTimeZone', example, 'channel', 'voice_call')
      );
      RAISE EXCEPTION '0204 accepted non-text zone on attempt';
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'zone-invalid-revise', 1, 'contact.revise.v1', 'device', 'zone-valid', 1,
        payload || jsonb_build_object('occurredTimeZone', example, 'reason', 'Correct time zone')
      );
      RAISE EXCEPTION '0204 accepted non-text zone on revise';
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0204 rejected edits left writes'; END IF;

  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    owner_id, 'zone-valid-change', 1, 'contact.revise.v1', 'device', 'zone-valid', 1,
    payload || '{"reason":"Correct time zone","occurredTimeZone":"Asia/Tokyo"}'
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_revisions WHERE contact_id = 'zone-valid' AND revision_number = 2
      AND snapshot->'occurredTimeZone' = '"Asia/Tokyo"'::jsonb
  ) THEN RAISE EXCEPTION '0204 rejected text zone change'; END IF;
END
$fixture$;

\if :{?seed_0203_zone_history}
COMMIT;
\else
ROLLBACK;
\endif
