\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0192_channel_history}
SET LOCAL fixture.seed_0192_channel_history = 'on';
CREATE TABLE public.fixture_0192_channel_commands (
  actor uuid NOT NULL,
  writer text NOT NULL,
  command_type text NOT NULL,
  aggregate_id text NOT NULL,
  base_revision integer NOT NULL,
  payload jsonb NOT NULL,
  replay_result jsonb NOT NULL
);
\endif

DO $fixture$
DECLARE
  seed_history boolean := current_setting('fixture.seed_0192_channel_history', true)
    IS NOT DISTINCT FROM 'on';
  actor record;
  draft jsonb;
  publication jsonb;
  version_id uuid;
  id_prefix text;
  common_payload jsonb;
  contact_payload jsonb;
  command_payload jsonb;
  example record;
  call_sql text;
  written jsonb;
  replayed jsonb;
  before_state jsonb;
  constraint_name text;
  stored_detail text;
  visible_detail constant text := E'\tCommunity event' || U&'\00A0';
  definition constant jsonb := '[{
    "question_id":"check","position":1,"prompt":"Did this occur?","type":"boolean","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  }]';
BEGIN
  IF seed_history AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0192_contact_revision_reason_whitespace' THEN
    RAISE EXCEPTION 'channel history requires the applied 0192 baseline';
  END IF;

  id_prefix := CASE WHEN seed_history THEN 'legacy-0193' ELSE 'fresh-0193' END;
  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
    'https://synthetic-' || id_prefix || '.example.test', 'owner'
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
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, 'channel-0193', 'Synthetic channel'
  ) AS result;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  common_payload := jsonb_build_object(
    'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
    'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC'
  );
  contact_payload := common_payload || jsonb_build_object(
    'questionnaireVersionId', version_id, 'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2, 'targetLinks', '[]'::jsonb,
    'answers', '[{"questionId":"check","state":"answered","type":"boolean","value":true}]'::jsonb
  );
  SELECT to_jsonb(result) INTO STRICT written FROM app_data.apply_contact_submit_v3(
    actor.app_user_id, 'channel-0193-base', 1, 'contact.submit.v1', 'channel-detail-device',
    id_prefix || '-revised', 0, contact_payload || jsonb_build_object(
      'contactId', id_prefix || '-revised', 'channel', 'voice_call', 'channelDetail', NULL
    )
  ) AS result;
  IF written->>'result_code' IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0193 could not establish a contact to revise: %', written;
  END IF;

  FOR example IN SELECT * FROM (VALUES
    ('apply_contact_submit_v3', 'contact.submit.v1', 'contactId', '-submitted', 0,
      'contacts_channel_detail_valid', E'\t', contact_payload),
    ('apply_contact_revise_v3', 'contact.revise.v1', 'contactId', '-revised', 1,
      'contacts_channel_detail_valid', U&'\00A0', contact_payload || jsonb_build_object('reason', 'Correct channel')),
    ('apply_contact_attempt_submit', 'contact.attempt.submit.v1', 'attemptId', '-attempted', 0,
      'contact_attempts_channel_detail_valid', E'\n' || U&'\00A0', common_payload)
  ) AS writers(writer, command_type, id_field, suffix, base_revision, expected_constraint, blank_detail, payload)
  LOOP
    command_payload := example.payload || jsonb_build_object(
      example.id_field, id_prefix || example.suffix, 'channel', 'other_direct', 'channelDetail', example.blank_detail
    );
    call_sql := format('SELECT to_jsonb(result) FROM app_data.%I($1,$2,1,$3,''channel-detail-device'',$4,$5,$6) AS result',
      example.writer);

    IF NOT seed_history THEN
      before_state := pg_temp.fixture_database_state();
      constraint_name := NULL;
      BEGIN
        EXECUTE call_sql INTO STRICT written USING actor.app_user_id, example.writer, example.command_type,
          id_prefix || example.suffix, example.base_revision, command_payload;
      EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS constraint_name = CONSTRAINT_NAME;
      END;
      IF constraint_name IS DISTINCT FROM example.expected_constraint
        OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
        RAISE EXCEPTION '0193 did not reject whitespace-only channel detail without writes through %', example.writer;
      END IF;
      command_payload := jsonb_set(command_payload, '{channelDetail}', to_jsonb(visible_detail));
    END IF;

    EXECUTE call_sql INTO STRICT written USING actor.app_user_id, example.writer, example.command_type,
      id_prefix || example.suffix, example.base_revision, command_payload;
    IF example.id_field = 'attemptId' THEN
      SELECT stored.channel_detail INTO STRICT stored_detail FROM app_data.contact_attempts AS stored
      WHERE stored.attempt_id = id_prefix || example.suffix;
    ELSE
      SELECT stored.channel_detail INTO STRICT stored_detail FROM app_data.contacts AS stored
      WHERE stored.contact_id = id_prefix || example.suffix;
    END IF;
    IF written->>'result_code' IS DISTINCT FROM 'accepted'
      OR stored_detail IS DISTINCT FROM command_payload->>'channelDetail' THEN
      RAISE EXCEPTION '0193 did not store the original channel detail through %: %', example.writer, written;
    END IF;

    IF seed_history THEN
      EXECUTE call_sql INTO STRICT replayed USING actor.app_user_id, example.writer, example.command_type,
        id_prefix || example.suffix, example.base_revision, command_payload;
      IF replayed->>'result_code' IS DISTINCT FROM 'duplicate'
        OR replayed->>'server_cursor' IS DISTINCT FROM written->>'server_cursor' THEN
        RAISE EXCEPTION '0192 did not replay the original channel command through %: %', example.writer, replayed;
      END IF;
      INSERT INTO public.fixture_0192_channel_commands VALUES (
        actor.app_user_id, example.writer, example.command_type, id_prefix || example.suffix,
        example.base_revision, command_payload, replayed
      );
    END IF;
  END LOOP;
END
$fixture$;

\if :{?seed_0192_channel_history}
CREATE TABLE public.fixture_0192_channel_state AS
SELECT pg_temp.fixture_database_state() AS business_state;
COMMIT;
\else
ROLLBACK;
\endif
