\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0195_optional_history}
SET LOCAL fixture.optional_history = 'seed';
CREATE TABLE public.fixture_0195_optional_history (
  actor_id uuid NOT NULL,
  submitted jsonb NOT NULL,
  business_state jsonb NOT NULL
);
\elif :{?check_0195_optional_history}
SET LOCAL fixture.optional_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.optional_history', true), '');
  actor record;
  actor_id_value uuid;
  target_id_value text;
  original jsonb;
  current_payload jsonb;
  proposed jsonb;
  result_row record;
  saved_state jsonb;
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
BEGIN
  IF history = 'check' THEN
    SELECT actor_id, submitted, business_state INTO STRICT actor_id_value, original, saved_state
    FROM public.fixture_0195_optional_history;
    IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0196_contact_revision_optional_fields'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0196 changed stored business rows or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0195_contact_revision_multichoice_equivalence' THEN
      RAISE EXCEPTION 'optional field history requires the 0195 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-optional-fields.example.test', 'owner'
    );
    actor_id_value := actor.app_user_id;
    INSERT INTO app_data.questionnaire_questions (
      questionnaire_version_id, question_id, position, prompt, question_type,
      is_required, allow_unknown, allow_refused, allow_not_applicable
    ) VALUES (actor.questionnaire_version_id, 'check', 1, 'Checked?', 'boolean', true, false, false, false);
    SELECT created.target->>'target_id' INTO STRICT target_id_value
    FROM app_data.create_promotion_target(
      actor_id_value, actor.workspace_id, actor.project_id, 'person', 'Synthetic', NULL, NULL, 'optional-target'
    ) AS created;
    original := jsonb_build_object(
      'contactId', 'optional-contact', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
      'channel', 'video_call', 'channelDetail', NULL, 'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2,
      'answers', '[{"questionId":"check","state":"answered","type":"boolean","value":true}]'::jsonb,
      'targetLinks', jsonb_build_array(jsonb_build_object(
        'targetId', target_id_value, 'targetType', 'person', 'followUpConsent', 'unknown',
        'institutionRepresentativeConfirmed', false, 'confirmStageZero', true
      ))
    );
  END IF;
  current_payload := jsonb_set(original, '{answers,0,stateReason}', 'null'::jsonb);
  current_payload := jsonb_set(current_payload, '{targetLinks,0,responseLevel}', 'null'::jsonb);
  proposed := current_payload || jsonb_build_object('reason', 'Correct interest', 'interestLevel', 4);
  current_payload := current_payload || jsonb_build_object('reason', 'Correct reach', 'reachCount', 2);

  SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
    actor_id_value, 'optional-submit', 1, 'contact.submit.v1', 'device-a', 'optional-contact', 0, original
  );
  IF result_row.result_code IS DISTINCT FROM expected_write THEN
    RAISE EXCEPTION '0196 submit or replay failed: %', result_row;
  END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    actor_id_value, 'optional-first', 1, 'contact.revise.v1', 'device-a', 'optional-contact', 1, current_payload
  );
  IF result_row.result_code IS DISTINCT FROM expected_write OR result_row.server_cursor IS DISTINCT FROM (
    SELECT command.server_cursor::text FROM app_data.processed_commands AS command
    WHERE command.app_user_id = actor_id_value AND command.command_id = 'optional-first'
  ) THEN
    RAISE EXCEPTION '0196 first correction or replay failed: %', result_row;
  END IF;

  IF history IN ('seed', 'check') THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      actor_id_value, 'optional-historical', 1, 'contact.revise.v1', 'device-b', 'optional-contact', 1, proposed
    );
    IF result_row.result_code IS DISTINCT FROM 'conflict'
      OR result_row.failure_code IS DISTINCT FROM 'contact_revision_conflict' THEN
      RAISE EXCEPTION '0196 expected historical conflict or exact replay, got %', result_row;
    END IF;
    IF history = 'seed' THEN
      INSERT INTO public.fixture_0195_optional_history VALUES (actor_id_value, original, pg_temp.fixture_database_state());
      RETURN;
    END IF;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0196 historical replay changed rows';
    END IF;
  END IF;

  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    actor_id_value, 'optional-second', 1, 'contact.revise.v1', 'device-b', 'optional-contact', 1, proposed
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0196 expected disjoint corrections to merge, got %', result_row;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM app_data.contacts AS contact
    JOIN app_data.contact_revisions AS revision
      ON revision.contact_id = contact.contact_id AND revision.revision_number = contact.current_revision
    WHERE contact.contact_id = 'optional-contact' AND contact.current_revision = 3
      AND contact.reach_count = 2 AND contact.interest_level = 4
      AND revision.snapshot->'answers' = current_payload->'answers'
      AND revision.snapshot->'targetLinks' = current_payload->'targetLinks'
  ) THEN
    RAISE EXCEPTION '0196 lost a correction or rewrote a stored field';
  END IF;
  IF app_data.contact_revision_changed_fields(original, current_payload) IS DISTINCT FROM ARRAY['reachCount']
    OR app_data.contact_revision_changed_fields(original,
      jsonb_set(original, '{answers,0,stateReason}', '"rule_skipped"')) IS DISTINCT FROM ARRAY['answers']
    OR app_data.contact_revision_changed_fields(original,
      jsonb_set(original, '{targetLinks,0,responseLevel}', '0')) IS DISTINCT FROM ARRAY['targetLinks']
    OR app_data.contact_revision_changed_fields(original,
      jsonb_set(original, '{answers,0,value}', 'false')) IS DISTINCT FROM ARRAY['answers'] THEN
    RAISE EXCEPTION '0196 changed comparison of real values';
  END IF;
END
$fixture$;

\if :{?seed_0195_optional_history}
COMMIT;
\else
ROLLBACK;
\endif
