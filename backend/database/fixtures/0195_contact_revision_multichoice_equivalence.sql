\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0194_choice_history}
SET LOCAL fixture.choice_history = 'seed';
CREATE TABLE public.fixture_0194_choice_equivalence (
  version_id uuid NOT NULL,
  business_state jsonb NOT NULL
);
\elif :{?check_0194_choice_history}
SET LOCAL fixture.choice_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.choice_history', true), '');
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
  actor record;
  draft jsonb;
  publication jsonb;
  version_id uuid;
  payload jsonb;
  first_payload jsonb;
  second_payload jsonb;
  example record;
  written record;
  fields jsonb;
  saved_state jsonb;
  definition constant jsonb := '[{
    "question_id":"topics","position":1,"prompt":"Topics?","type":"multi_choice","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false,
    "minimum_selections":1,"maximum_selections":3,"options":[
      {"option_id":"blue","position":1,"label":"Blue"},
      {"option_id":"red","position":2,"label":"Red"},
      {"option_id":"green","position":3,"label":"Green"}
    ]
  }]';
BEGIN
  IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0194_contact_revision_time_equivalence' THEN
    RAISE EXCEPTION 'multi-choice history requires the applied 0194 baseline';
  END IF;
  IF history = 'check' THEN
    SELECT history_row.version_id, business_state INTO STRICT version_id, saved_state
    FROM public.fixture_0194_choice_equivalence AS history_row;
    IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0195_contact_revision_multichoice_equivalence'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0195 changed existing business rows or receipts';
    END IF;
  END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
    'https://synthetic-multiple-choice-order.example.test', 'owner'
  );
  IF history <> 'check' THEN
    SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
      actor.app_user_id, actor.workspace_id, actor.project_id, NULL
    ) AS result;
    SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
      actor.app_user_id, actor.workspace_id, actor.project_id,
      (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
    ) AS result;
    SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
      actor.app_user_id, actor.workspace_id, actor.project_id,
      (draft->>'draft_id')::uuid, (draft->>'revision')::integer, 'choice-order-fixture', 'Synthetic choices'
    ) AS result;
    version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  END IF;
  FOR example IN SELECT * FROM (VALUES
    ('choice-order', '["red","green","blue"]'::jsonb, '["blue","green","red"]'::jsonb, 'accepted'),
    ('changed-choices', '["red","green"]'::jsonb, '["blue","red"]'::jsonb, 'conflict')
  ) AS examples(label, first_choices, second_choices, expected_result)
  LOOP
    payload := jsonb_build_object(
      'contactId', example.label, 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', version_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
      'channel', 'video_call', 'channelDetail', NULL, 'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2, 'targetLinks', '[]'::jsonb,
      'answers', '[{"questionId":"topics","state":"answered","type":"multi_choice","value":["green","red","blue"]}]'::jsonb
    );
    SELECT * INTO STRICT written FROM app_data.apply_contact_submit_v3(
      actor.app_user_id, example.label || '-submit', 1, 'contact.submit.v1', 'device-a', example.label, 0, payload
    );
    IF written.result_code IS DISTINCT FROM expected_write OR written.server_cursor IS DISTINCT FROM (
      SELECT command.server_cursor::text FROM app_data.processed_commands AS command
      WHERE command.app_user_id = actor.app_user_id AND command.command_id = example.label || '-submit'
    ) THEN
      RAISE EXCEPTION '0195 submit or replay failed for %: %', example.label, written;
    END IF;
    first_payload := jsonb_set(payload, '{answers,0,value}', example.first_choices) ||
      jsonb_build_object('reason', 'Correct reach', 'reachCount', 2);
    SELECT * INTO STRICT written FROM app_data.apply_contact_revise_v3(
      actor.app_user_id, example.label || '-first', 1, 'contact.revise.v1', 'device-a', example.label, 1, first_payload
    );
    IF written.result_code IS DISTINCT FROM expected_write OR written.server_cursor IS DISTINCT FROM (
      SELECT command.server_cursor::text FROM app_data.processed_commands AS command
      WHERE command.app_user_id = actor.app_user_id AND command.command_id = example.label || '-first'
    ) THEN
      RAISE EXCEPTION '0195 first correction or replay failed for %: %', example.label, written;
    END IF;

    IF history = 'seed' THEN
      CONTINUE;
    END IF;
    second_payload := jsonb_set(payload, '{answers,0,value}', example.second_choices) ||
      jsonb_build_object('reason', 'Correct interest', 'interestLevel', 4);
    SELECT * INTO STRICT written FROM app_data.apply_contact_revise_v3(
      actor.app_user_id, example.label || '-second', 1, 'contact.revise.v1', 'device-b', example.label, 1, second_payload
    );
    IF written.result_code IS DISTINCT FROM example.expected_result THEN
      RAISE EXCEPTION '0195 expected % for %, got %', example.expected_result, example.label, written;
    END IF;
    IF example.expected_result = 'accepted' AND NOT EXISTS (
      SELECT 1 FROM app_data.contacts AS contact
      JOIN app_data.contact_revisions AS revision
        ON revision.contact_id = contact.contact_id AND revision.revision_number = contact.current_revision
      JOIN app_data.contact_answers AS answer
        ON answer.contact_id = contact.contact_id AND answer.revision_number = contact.current_revision
      WHERE contact.contact_id = example.label AND contact.current_revision = 3
        AND contact.reach_count = 2 AND contact.interest_level = 4
        AND revision.snapshot#>'{answers,0,value}' = example.first_choices
        AND to_jsonb(answer.multi_choice_values) = example.first_choices
    ) THEN
      RAISE EXCEPTION '0195 did not preserve both corrections and stored answer order';
    END IF;
    IF example.expected_result = 'conflict' THEN
      SELECT conflict_payload->'conflictingFields' INTO fields
      FROM app_data.read_contact_revision_conflict(
        actor.app_user_id, actor.workspace_id, actor.project_id, example.label || '-second'
      );
      IF fields IS DISTINCT FROM '["answers"]'::jsonb THEN
        RAISE EXCEPTION '0195 did not preserve a real option membership conflict';
      END IF;
    END IF;
  END LOOP;

  IF history = 'seed' THEN
    INSERT INTO public.fixture_0194_choice_equivalence VALUES (version_id, pg_temp.fixture_database_state());
  END IF;
END
$fixture$;

\if :{?seed_0194_choice_history}
COMMIT;
\else
ROLLBACK;
\endif
