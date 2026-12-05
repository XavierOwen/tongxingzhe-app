\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0183_questionnaire_answer_state_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE
  answer_target oid := 'app_data.questionnaire_answer_errors_v1(uuid,jsonb,boolean)'::regprocedure;
  answer_source text;
  old_answer_source text;
BEGIN
  IF (SELECT count(*) FROM pg_proc AS procedure_row
      WHERE procedure_row.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0183_questionnaire_answer_state_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0183_questionnaire_answer_state_catalog AS old_catalog
      LEFT JOIN pg_proc AS current_proc ON current_proc.oid = old_catalog.oid
      WHERE CASE WHEN old_catalog.oid = answer_target THEN
          old_catalog.catalog_row - ARRAY['prosrc', 'proargdefaults']
            IS DISTINCT FROM to_jsonb(current_proc) - ARRAY['prosrc', 'proargdefaults']
          OR regexp_replace(old_catalog.catalog_row->>'proargdefaults', ':location -?[0-9]+', ':location 0', 'g')
            IS DISTINCT FROM regexp_replace(current_proc.proargdefaults::text, ':location -?[0-9]+', ':location 0', 'g')
        ELSE old_catalog.catalog_row IS DISTINCT FROM to_jsonb(current_proc)
      END
    ) THEN
    RAISE EXCEPTION '0184 changed the function catalog beyond answer-state validation';
  END IF;

  SELECT procedure_row.prosrc INTO STRICT answer_source
  FROM pg_proc AS procedure_row
  WHERE procedure_row.oid = answer_target;
  SELECT old_catalog.catalog_row->>'prosrc' INTO STRICT old_answer_source
  FROM public.fixture_0183_questionnaire_answer_state_catalog AS old_catalog
  WHERE old_catalog.oid = answer_target;

  IF answer_source IS NOT DISTINCT FROM old_answer_source
    OR answer_source NOT LIKE '%state_value IS NULL OR state_value NOT IN%'
    OR answer_source NOT LIKE '%invalid_answer_state:%'
  THEN
    RAISE EXCEPTION '0184 answer_state NULL validation is missing';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0183_questionnaire_answer_state_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0183_questionnaire_answer_state_snapshot%ROWTYPE;
  item public.fixture_0183_questionnaire_answer_state_case%ROWTYPE;
  context_row jsonb;
  read_document jsonb;
  replay_document jsonb;
  receipt_document jsonb;
  result_document jsonb;
  command_document jsonb;
  draft_document jsonb;
  state_before jsonb;
  fresh_payload jsonb;
  invalid_answer jsonb;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0183_questionnaire_answer_state_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0183_questionnaire_answer_state_case;
  context_row := item.context;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0184 changed existing app_data/app_private rows';
  END IF;
  PERFORM pg_temp.fixture_0183_questionnaire_answer_state_assert_catalog();

  SELECT q.questionnaire_definition INTO STRICT read_document
  FROM app_data.read_published_questionnaire(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    item.published_version_id
  ) AS q;
  SELECT p.publication INTO STRICT replay_document
  FROM app_data.publish_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    item.published_draft_id,
    2,
    item.publish_request_id,
    'Pre-0184 answer state publication'
  ) AS p;
  SELECT to_jsonb(request_row) INTO STRICT receipt_document
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND request_row.request_id = item.publish_request_id;
  IF read_document IS DISTINCT FROM item.published_read_document
    OR replay_document IS DISTINCT FROM item.published_document
    OR receipt_document IS DISTINCT FROM item.published_receipt THEN
    RAISE EXCEPTION '0184 changed the old published questionnaire, exact replay, or receipt';
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0184 changed rows during legacy publication replay';
  END IF;

  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_contact_submit_v3(
    (context_row->>'app_user_id')::uuid,
    item.valid_submit_command_id,
    1,
    'contact.submit.v1',
    '0183-upgrade-device',
    item.valid_submit_contact_id,
    0,
    item.valid_submit_payload
  ) AS result_row;
  SELECT to_jsonb(command_row) INTO STRICT command_document
  FROM app_data.processed_commands AS command_row
  WHERE command_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND command_row.command_id = item.valid_submit_command_id;
  IF result_document->>'result_code' IS DISTINCT FROM 'duplicate'
    OR result_document->>'server_cursor' IS DISTINCT FROM item.valid_submit_result->>'server_cursor'
    OR result_document IS DISTINCT FROM item.valid_submit_replay_result
    OR command_document IS DISTINCT FROM item.valid_submit_command THEN
    RAISE EXCEPTION '0184 changed valid submit replay or command receipt: %', result_document;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0184 changed rows during valid submit replay';
  END IF;

  SELECT d.content INTO STRICT draft_document
  FROM app_data.contact_drafts AS d
  WHERE d.app_user_id = (context_row->>'app_user_id')::uuid
    AND d.draft_id = item.v2_draft_id;
  IF draft_document IS DISTINCT FROM item.v2_draft_payload THEN
    RAISE EXCEPTION '0184 changed the old v2 missing-state draft content';
  END IF;
  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_draft_upsert_v2(
    (context_row->>'app_user_id')::uuid,
    item.v2_draft_command_id,
    1,
    'draft.upsert.v1',
    '0183-upgrade-device',
    item.v2_draft_id,
    0,
    item.v2_draft_payload
  ) AS result_row;
  SELECT to_jsonb(command_row) INTO STRICT command_document
  FROM app_data.processed_commands AS command_row
  WHERE command_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND command_row.command_id = item.v2_draft_command_id;
  IF result_document->>'result_code' IS DISTINCT FROM 'duplicate'
    OR result_document->>'server_cursor' IS DISTINCT FROM item.v2_draft_result->>'server_cursor'
    OR result_document IS DISTINCT FROM item.v2_draft_replay_result
    OR command_document IS DISTINCT FROM item.v2_draft_command THEN
    RAISE EXCEPTION '0184 did not preserve old missing-state v2 draft replay exactly: %', result_document;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0184 changed rows during v2 missing-state draft duplicate replay';
  END IF;

  SELECT d.content INTO STRICT draft_document
  FROM app_data.contact_drafts AS d
  WHERE d.app_user_id = (context_row->>'app_user_id')::uuid
    AND d.draft_id = item.v3_draft_id;
  IF draft_document IS DISTINCT FROM item.v3_draft_payload THEN
    RAISE EXCEPTION '0184 changed the old v3 null-state draft content';
  END IF;
  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_draft_upsert_v3(
    (context_row->>'app_user_id')::uuid,
    item.v3_draft_command_id,
    1,
    'draft.upsert.v1',
    '0183-upgrade-device',
    item.v3_draft_id,
    0,
    item.v3_draft_payload
  ) AS result_row;
  SELECT to_jsonb(command_row) INTO STRICT command_document
  FROM app_data.processed_commands AS command_row
  WHERE command_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND command_row.command_id = item.v3_draft_command_id;
  IF result_document->>'result_code' IS DISTINCT FROM 'duplicate'
    OR result_document->>'server_cursor' IS DISTINCT FROM item.v3_draft_result->>'server_cursor'
    OR result_document IS DISTINCT FROM item.v3_draft_replay_result
    OR command_document IS DISTINCT FROM item.v3_draft_command THEN
    RAISE EXCEPTION '0184 did not preserve old null-state v3 draft replay exactly: %', result_document;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0184 changed rows during v3 null-state draft duplicate replay';
  END IF;

  FOR invalid_answer IN
    SELECT submitted.item FROM (VALUES
      (jsonb_build_object(
        'questionId', 'consent', 'state', 'answered', 'type', 'boolean', 'value', false
      ) - 'state'),
      (jsonb_build_object(
        'questionId', 'consent', 'state', NULL, 'type', 'boolean', 'value', false
      ))
    ) AS submitted(item)
  LOOP
    fresh_payload := jsonb_set(
      item.valid_submit_payload || jsonb_build_object(
        'contactId', 'post-0184-invalid-state-submit-' || CASE WHEN invalid_answer ? 'state' THEN 'null' ELSE 'missing' END
      ),
      '{answers}',
      jsonb_build_array(invalid_answer)
    );
    state_before := pg_temp.fixture_database_state();
    SELECT to_jsonb(result_row) INTO STRICT result_document
    FROM app_data.apply_contact_submit_v3(
      (context_row->>'app_user_id')::uuid,
      'post-0184-invalid-state-submit-' || CASE WHEN invalid_answer ? 'state' THEN 'null' ELSE 'missing' END,
      1,
      'contact.submit.v1',
      '0183-upgrade-device',
      fresh_payload->>'contactId',
      0,
      fresh_payload
    ) AS result_row;
    IF result_document->>'result_code' IS DISTINCT FROM 'rejected'
      OR result_document->>'failure_code' IS DISTINCT FROM 'invalid_answer_state:consent'
      OR result_document->>'server_cursor' IS NOT NULL
      OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
      OR EXISTS (
        SELECT 1 FROM app_data.processed_commands AS command_row
        WHERE command_row.app_user_id = (context_row->>'app_user_id')::uuid
          AND command_row.command_id = 'post-0184-invalid-state-submit-' || CASE WHEN invalid_answer ? 'state' THEN 'null' ELSE 'missing' END
      ) THEN
      RAISE EXCEPTION '0184 fresh invalid-state submit was not rejected without writes: %', result_document;
    END IF;

    fresh_payload := jsonb_build_object(
      'draftId', 'post-0184-invalid-state-draft-' || CASE WHEN invalid_answer ? 'state' THEN 'null' ELSE 'missing' END,
      'workspaceId', (context_row->>'workspace_id')::uuid,
      'projectId', (context_row->>'project_id')::uuid,
      'questionnaireVersionId', item.published_version_id,
      'createdAtUtc', '2030-04-02T18:00:00Z',
      'updatedAtUtc', '2030-04-02T18:05:00Z',
      'targetLinks', '[]'::jsonb,
      'answers', jsonb_build_array(invalid_answer)
    );
    state_before := pg_temp.fixture_database_state();
    SELECT to_jsonb(result_row) INTO STRICT result_document
    FROM app_data.apply_draft_upsert_v3(
      (context_row->>'app_user_id')::uuid,
      fresh_payload->>'draftId',
      1,
      'draft.upsert.v1',
      '0183-upgrade-device',
      fresh_payload->>'draftId',
      0,
      fresh_payload
    ) AS result_row;
    IF result_document->>'result_code' IS DISTINCT FROM 'rejected'
      OR result_document->>'failure_code' IS DISTINCT FROM 'invalid_answer_state:consent'
      OR result_document->>'server_cursor' IS NOT NULL
      OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
      OR EXISTS (
        SELECT 1 FROM app_data.processed_commands AS command_row
        WHERE command_row.app_user_id = (context_row->>'app_user_id')::uuid
          AND command_row.command_id = fresh_payload->>'draftId'
      ) THEN
      RAISE EXCEPTION '0184 fresh invalid-state draft was not rejected without writes: %', result_document;
    END IF;
  END LOOP;
END
$function$;

