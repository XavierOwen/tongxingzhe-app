\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0191_reason_history}
SET LOCAL fixture.seed_0191_reason_history = 'on';
CREATE TABLE public.fixture_0191_revision_reasons (
  actor uuid NOT NULL,
  writer text NOT NULL,
  command_type text NOT NULL,
  contact_id text NOT NULL,
  base_revision integer NOT NULL,
  payload jsonb NOT NULL,
  replay_result jsonb NOT NULL
);
\endif

DO $fixture$
DECLARE
  seed_history boolean := current_setting('fixture.seed_0191_reason_history', true)
    IS NOT DISTINCT FROM 'on';
  actor record;
  draft jsonb;
  publication jsonb;
  version_id uuid;
  fixture_contact_id text;
  identity_payload jsonb;
  full_payload jsonb;
  command_payload jsonb;
  example record;
  written jsonb;
  replayed jsonb;
  state_before jsonb;
  rejection text;
  call_sql text;
  definition constant jsonb := '[{
    "question_id":"check","position":1,"prompt":"Did this occur?","type":"boolean","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  }]';
BEGIN
  IF seed_history AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0191_questionnaire_number_unit_whitespace' THEN
    RAISE EXCEPTION 'revision reason history requires the applied 0191 baseline';
  END IF;

  fixture_contact_id := CASE WHEN seed_history THEN 'legacy-reason-0192' ELSE 'fresh-reason-0192' END;
  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
    'https://synthetic-' || fixture_contact_id || '.example.test', 'owner'
  );
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id, NULL
  ) AS result;
  SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
  ) AS result;
  SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, 'reason-0192', 'Synthetic test'
  ) AS result;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  identity_payload := jsonb_build_object(
    'contactId', fixture_contact_id, 'workspaceId', actor.workspace_id, 'projectId', actor.project_id
  );
  full_payload := identity_payload || jsonb_build_object(
    'questionnaireVersionId', version_id,
    'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC',
    'channel', 'voice_call', 'channelDetail', NULL, 'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2, 'targetLinks', '[]'::jsonb,
    'answers', '[{"questionId":"check","state":"answered","type":"boolean","value":true}]'::jsonb
  );
  SELECT to_jsonb(result) INTO STRICT written FROM app_data.apply_contact_submit_v3(
    actor.app_user_id, 'reason-0192-submit', 1, 'contact.submit.v1', 'revision-reason-device',
    fixture_contact_id, 0, full_payload
  ) AS result;
  IF written->>'result_code' IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0192 could not establish a submitted contact: %', written;
  END IF;

  FOR example IN SELECT * FROM (VALUES
    (1, 'apply_contact_revise_v3', 'contact.revise.v1', 'invalid contact revision payload', E'\t', full_payload),
    (2, 'apply_contact_void_v3', 'contact.void.v1', 'invalid void payload', U&'\00A0', identity_payload)
  ) AS writers(base_revision, writer, command_type, error_text, blank_reason, payload)
  ORDER BY base_revision
  LOOP
    command_payload := example.payload || jsonb_build_object('reason', example.blank_reason);
    call_sql := format('SELECT to_jsonb(result) FROM app_data.%I($1,$2,1,$3,''revision-reason-device'',$4,$5,$6) AS result',
      example.writer);

    IF NOT seed_history THEN
      state_before := pg_temp.fixture_database_state();
      rejection := NULL;
      BEGIN
        EXECUTE call_sql INTO STRICT written USING actor.app_user_id, example.writer, example.command_type,
          fixture_contact_id, example.base_revision, command_payload;
      EXCEPTION WHEN invalid_parameter_value THEN
        GET STACKED DIAGNOSTICS rejection = MESSAGE_TEXT;
      END;
      IF rejection IS DISTINCT FROM example.error_text OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before THEN
        RAISE EXCEPTION '0192 did not reject whitespace-only reason without writes through %', example.writer;
      END IF;
      command_payload := jsonb_set(command_payload, '{reason}', to_jsonb('  Visible reason  '::text));
    END IF;

    EXECUTE call_sql INTO STRICT written USING actor.app_user_id, example.writer, example.command_type,
      fixture_contact_id, example.base_revision, command_payload;
    IF written->>'result_code' IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions AS saved
      WHERE saved.contact_id = fixture_contact_id AND saved.revision_number = example.base_revision + 1
        AND saved.reason = CASE WHEN seed_history THEN example.blank_reason ELSE 'Visible reason' END
    ) THEN
      RAISE EXCEPTION '0192 reason was not saved through %: %', example.writer, written;
    END IF;
    IF seed_history THEN
      EXECUTE call_sql INTO STRICT replayed USING actor.app_user_id, example.writer, example.command_type,
        fixture_contact_id, example.base_revision, command_payload;
      IF replayed->>'result_code' IS DISTINCT FROM 'duplicate'
        OR replayed->>'server_cursor' IS DISTINCT FROM written->>'server_cursor' THEN
        RAISE EXCEPTION '0191 did not preserve the original command through %: %', example.writer, replayed;
      END IF;
      INSERT INTO public.fixture_0191_revision_reasons VALUES (
        actor.app_user_id, example.writer, example.command_type, fixture_contact_id,
        example.base_revision, command_payload, replayed
      );
    END IF;
  END LOOP;
END
$fixture$;

\if :{?seed_0191_reason_history}
CREATE TABLE public.fixture_0191_revision_reason_state AS
SELECT pg_temp.fixture_database_state() AS business_state;
COMMIT;
\else
ROLLBACK;
\endif
