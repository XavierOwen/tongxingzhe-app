\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0201_instant_history}
SET LOCAL fixture.instant_history = 'seed';
CREATE TABLE public.fixture_0201_instant_history (
  actor_id uuid NOT NULL, submitted jsonb NOT NULL, submit_cursor text NOT NULL,
  attempt_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0201_instant_history}
SET LOCAL fixture.instant_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.instant_history', true), '');
  actor record;
  owner_id uuid;
  original jsonb;
  attempt jsonb;
  payload jsonb;
  result_row record;
  submit_cursor text;
  attempt_cursor text;
  saved_state jsonb;
  example text;
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
  bad_message constant text := 'contact occurrence requires an explicit instant';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.submitted, h.submit_cursor, h.attempt_cursor, h.business_state
    INTO STRICT owner_id, original, submit_cursor, attempt_cursor, saved_state FROM public.fixture_0201_instant_history h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0202_contact_occurrence_instants'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0202 changed historical rows or receipts';
    END IF;
    SET LOCAL TIME ZONE 'America/Chicago';
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0201_contact_target_link_typed_fields' THEN
      RAISE EXCEPTION 'instant history requires the 0201 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-instant-0202.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    original := jsonb_build_object(
      'contactId', 'instant-legacy', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-01-08T18:00:00', 'occurredTimeZone', 'America/Chicago', 'channel', 'voice_call',
      'location', jsonb_build_object('kind', 'not_applicable'), 'reachCount', 1, 'interestLevel', 2,
      'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
  END IF;
  attempt := jsonb_build_object('attemptId', 'instant-attempt', 'workspaceId', original->'workspaceId',
    'projectId', original->'projectId', 'occurredAtUtc', 'infinity', 'occurredTimeZone', 'UTC', 'channel', 'voice_call');
  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, 'instant-legacy-submit', 1, 'contact.submit.v1', 'device', 'instant-legacy', 0, original
    );
    IF result_row.result_code IS DISTINCT FROM expected_write
      OR (history = 'check' AND result_row.server_cursor IS DISTINCT FROM submit_cursor) THEN
      RAISE EXCEPTION '0202 submit replay: %', result_row;
    END IF;
    submit_cursor := result_row.server_cursor;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_attempt_submit(
      owner_id, 'instant-old-attempt', 1, 'contact.attempt.submit.v1', 'device', 'instant-attempt', 0, attempt
    );
    IF result_row.result_code IS DISTINCT FROM expected_write
      OR (history = 'check' AND result_row.server_cursor IS DISTINCT FROM attempt_cursor) THEN
      RAISE EXCEPTION '0202 attempt replay: %', result_row;
    END IF;
    IF history = 'seed' THEN
      INSERT INTO public.fixture_0201_instant_history VALUES (
        owner_id, original, submit_cursor, result_row.server_cursor, pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
    SET LOCAL TIME ZONE 'UTC';
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0202 replay left writes'; END IF;
    SET LOCAL TIME ZONE 'America/Chicago';
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'instant-interest', 1, 'contact.revise.v1', 'device', 'instant-legacy', 1,
      original || '{"reason":"Correct interest","interestLevel":4}'
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contacts WHERE contact_id = 'instant-legacy' AND interest_level = 4
        AND occurred_at_utc = timestamptz '2030-01-08T18:00:00Z'
    ) THEN RAISE EXCEPTION '0202 reinterpreted a legacy instant during an unrelated edit'; END IF;
  END IF;

  SET LOCAL TIME ZONE 'America/Chicago';
  payload := original || '{"contactId":"instant-contact","occurredAtUtc":"2030-01-08T12:00:00.000123-06:00"}';
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
    owner_id, 'instant-submit', 1, 'contact.submit.v1', 'device', 'instant-contact', 0, payload
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contacts WHERE contact_id = 'instant-contact'
      AND occurred_at_utc = timestamptz '2030-01-08T18:00:00.000123Z'
  ) THEN RAISE EXCEPTION '0202 lost the explicit offset or precision'; END IF;
  attempt := attempt || '{"attemptId":"instant-new-attempt"}';
  saved_state := pg_temp.fixture_database_state();
  FOREACH example IN ARRAY ARRAY['2030-01-08T18:00:00', 'infinity', '-infinity', 'now', '2030-01-08'] LOOP
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
        owner_id, 'instant-invalid', 1, 'contact.submit.v1', 'device', 'instant-invalid', 0,
        original || jsonb_build_object('contactId', 'instant-invalid', 'occurredAtUtc', example)
      );
      RAISE EXCEPTION '0202 accepted ambiguous submit: %', example;
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_attempt_submit(
        owner_id, 'instant-attempt-new', 1, 'contact.attempt.submit.v1', 'device', 'instant-new-attempt', 0,
        attempt || jsonb_build_object('occurredAtUtc', example)
      );
      RAISE EXCEPTION '0202 accepted ambiguous attempt: %', example;
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'instant-change', 1, 'contact.revise.v1', 'device', 'instant-contact', 1,
        payload || jsonb_build_object('occurredAtUtc', example, 'reason', 'Correct time')
      );
      RAISE EXCEPTION '0202 accepted ambiguous correction: %', example;
    EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> bad_message THEN RAISE; END IF;
    END;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0202 failed writes left rows'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_attempt_submit(
    owner_id, 'instant-attempt-new', 1, 'contact.attempt.submit.v1', 'device', 'instant-new-attempt', 0,
    attempt || '{"occurredAtUtc":"1970-01-01T00:00:00Z"}'
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0202 valid attempt failed'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    owner_id, 'instant-change', 1, 'contact.revise.v1', 'device', 'instant-contact', 1,
    payload || '{"occurredAtUtc":"2030-01-08T20:00:00+01:00","reason":"Correct time"}'
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contacts WHERE contact_id = 'instant-contact'
      AND occurred_at_utc = timestamptz '2030-01-08T19:00:00Z'
  ) THEN RAISE EXCEPTION '0202 valid correction failed'; END IF;
END
$fixture$;

\if :{?seed_0201_instant_history}
COMMIT;
\else
ROLLBACK;
\endif
