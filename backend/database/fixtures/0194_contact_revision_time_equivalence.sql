\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0193_time_history}
SET LOCAL fixture.time_history = 'seed';
CREATE TABLE public.fixture_0193_time_equivalence (business_state jsonb NOT NULL);
\elif :{?check_0193_time_history}
SET LOCAL fixture.time_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.time_history', true), '');
  actor record;
  example record;
  contact_id_value text;
  base_payload jsonb;
  first_payload jsonb;
  second_payload jsonb;
  written record;
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
BEGIN
  IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0193_contact_channel_detail_whitespace' THEN
    RAISE EXCEPTION 'contact time history requires the applied 0193 baseline';
  END IF;
  IF history = 'check' THEN
    IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0194_contact_revision_time_equivalence'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM
        (SELECT business_state FROM public.fixture_0193_time_equivalence) THEN
      RAISE EXCEPTION '0194 changed existing business rows or receipts';
    END IF;
  END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
    'https://synthetic-contact-time-equivalence.example.test', 'owner'
  );
  FOR example IN SELECT * FROM (VALUES
    ('zero', '.000Z', 'Z', '.000000Z', 'UTC', 'UTC', 'accepted'),
    ('microsecond', '.123456Z', '.1234560Z', '.12345600Z', 'UTC', 'UTC', 'accepted'),
    ('instant-change', '.000Z', '.000001Z', '.000002Z', 'UTC', 'UTC', 'conflict'),
    ('zone-change', '.000Z', '.000Z', '.000Z', 'America/Chicago', 'America/New_York', 'conflict')
  ) AS cases(label, base_time, first_time, second_time, first_zone, second_zone, expected_result)
  LOOP
    contact_id_value := 'time-equivalence-' || example.label;
    base_payload := jsonb_build_object(
      'contactId', contact_id_value, 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-01-08T18:00:00' || example.base_time, 'occurredTimeZone', 'UTC',
      'channel', 'video_call', 'channelDetail', NULL, 'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
    first_payload := base_payload || jsonb_build_object(
      'reason', 'Correct reach', 'reachCount', 2,
      'occurredAtUtc', '2030-01-08T18:00:00' || example.first_time, 'occurredTimeZone', example.first_zone
    );
    second_payload := base_payload || jsonb_build_object(
      'reason', 'Correct interest', 'interestLevel', 4,
      'occurredAtUtc', '2030-01-08T18:00:00' || example.second_time, 'occurredTimeZone', example.second_zone
    );

    SELECT * INTO STRICT written FROM app_data.apply_contact_submit_v3(
      actor.app_user_id, contact_id_value || '-submit', 1, 'contact.submit.v1', 'device-a',
      contact_id_value, 0, base_payload
    );
    IF written.result_code IS DISTINCT FROM expected_write OR written.server_cursor IS DISTINCT FROM (
      SELECT command.server_cursor::text FROM app_data.processed_commands AS command
      WHERE command.app_user_id = actor.app_user_id AND command.command_id = contact_id_value || '-submit'
    ) THEN
      RAISE EXCEPTION '0194 submit or replay failed for %: %', example.label, written;
    END IF;
    SELECT * INTO STRICT written FROM app_data.apply_contact_revise_v3(
      actor.app_user_id, contact_id_value || '-first', 1, 'contact.revise.v1', 'device-a',
      contact_id_value, 1, first_payload
    );
    IF written.result_code IS DISTINCT FROM expected_write OR written.server_cursor IS DISTINCT FROM (
      SELECT command.server_cursor::text FROM app_data.processed_commands AS command
      WHERE command.app_user_id = actor.app_user_id AND command.command_id = contact_id_value || '-first'
    ) THEN
      RAISE EXCEPTION '0194 first correction or replay failed for %: %', example.label, written;
    END IF;

    IF history = 'seed' THEN
      CONTINUE;
    END IF;
    SELECT * INTO STRICT written FROM app_data.apply_contact_revise_v3(
      actor.app_user_id, contact_id_value || '-second', 1, 'contact.revise.v1', 'device-b',
      contact_id_value, 1, second_payload
    );
    IF written.result_code IS DISTINCT FROM example.expected_result THEN
      RAISE EXCEPTION '0194 expected % for %, got %', example.expected_result, example.label, written;
    END IF;
    IF example.expected_result = 'accepted' AND NOT EXISTS (
      SELECT 1 FROM app_data.contacts AS contact
      JOIN app_data.contact_revisions AS revision
        ON revision.contact_id = contact.contact_id AND revision.revision_number = contact.current_revision
      WHERE contact.contact_id = contact_id_value AND contact.current_revision = 3
        AND contact.reach_count = 2 AND contact.interest_level = 4
        AND revision.snapshot->>'occurredAtUtc' = first_payload->>'occurredAtUtc'
    ) THEN
      RAISE EXCEPTION '0194 did not preserve both corrections and the current time text for %', example.label;
    END IF;
    IF example.expected_result = 'conflict' AND NOT EXISTS (
      SELECT 1 FROM app_data.read_contact_revision_conflict(
        actor.app_user_id, actor.workspace_id, actor.project_id, contact_id_value || '-second'
      ) AS conflict
      WHERE conflict.conflict_payload->'conflictingFields' = '["occurredAt"]'::jsonb
    ) THEN
      RAISE EXCEPTION '0194 did not preserve an actual occurredAt conflict for %', example.label;
    END IF;
  END LOOP;

  IF history = 'seed' THEN
    INSERT INTO public.fixture_0193_time_equivalence VALUES (pg_temp.fixture_database_state());
  END IF;
END
$fixture$;

\if :{?seed_0193_time_history}
COMMIT;
\else
ROLLBACK;
\endif
