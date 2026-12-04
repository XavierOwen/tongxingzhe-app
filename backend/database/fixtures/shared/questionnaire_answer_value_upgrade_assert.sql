\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0182_questionnaire_answer_value_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE
  answer_target oid := 'app_data.questionnaire_answer_errors_v1(uuid,jsonb,boolean)'::regprocedure;
  draft_target oid := 'app_data.apply_draft_upsert_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  answer_source text;
  draft_source text;
BEGIN
  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0182_questionnaire_answer_value_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0182_questionnaire_answer_value_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = answer_target THEN
          old.catalog_row - ARRAY['prosrc', 'proargdefaults']
            IS DISTINCT FROM to_jsonb(current) - ARRAY['prosrc', 'proargdefaults']
          OR regexp_replace(old.catalog_row->>'proargdefaults', ':location -?[0-9]+', ':location 0', 'g')
            IS DISTINCT FROM regexp_replace(current.proargdefaults::text, ':location -?[0-9]+', ':location 0', 'g')
        WHEN old.oid = draft_target
          THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    ) THEN
    RAISE EXCEPTION '0183 changed the function catalog beyond answer validation and v2 draft replay';
  END IF;

  SELECT procedure.prosrc INTO STRICT answer_source
  FROM pg_proc AS procedure
  WHERE procedure.oid = answer_target;
  SELECT procedure.prosrc INTO STRICT draft_source
  FROM pg_proc AS procedure
  WHERE procedure.oid = draft_target;

  IF answer_source IS NOT DISTINCT FROM (
      SELECT old.catalog_row->>'prosrc'
      FROM public.fixture_0182_questionnaire_answer_value_catalog AS old
      WHERE old.oid = answer_target
    )
    OR answer_source NOT LIKE '%answer_value IS NULL%'
    OR answer_source NOT LIKE '%answer_value_invalid:%'
  THEN
    RAISE EXCEPTION '0183 answer_value NULL validation is missing';
  END IF;

  IF draft_source IS NOT DISTINCT FROM (
      SELECT old.catalog_row->>'prosrc'
      FROM public.fixture_0182_questionnaire_answer_value_catalog AS old
      WHERE old.oid = draft_target
    )
    OR draft_source NOT LIKE '%processed.protocol_version = client_protocol_version%'
    OR draft_source NOT LIKE '%feed.change_payload - ARRAY[''serverRevision'', ''sourceDeviceId''] = typed_payload%'
  THEN
    RAISE EXCEPTION '0183 v2 draft replay-before-validation is missing';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0182_questionnaire_answer_value_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0182_questionnaire_answer_value_snapshot%ROWTYPE;
  item public.fixture_0182_questionnaire_answer_value_case%ROWTYPE;
  context_row jsonb;
  read_document jsonb;
  replay_document jsonb;
  receipt_document jsonb;
  result_document jsonb;
  command_document jsonb;
  draft_document jsonb;
  state_before jsonb;
  fresh_payload jsonb;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0182_questionnaire_answer_value_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0182_questionnaire_answer_value_case;
  context_row := item.context;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 changed existing app_data/app_private rows';
  END IF;
  PERFORM pg_temp.fixture_0182_questionnaire_answer_value_assert_catalog();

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
    'Pre-0183 answer value publication'
  ) AS p;
  SELECT to_jsonb(request_row) INTO STRICT receipt_document
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND request_row.request_id = item.publish_request_id;
  IF read_document IS DISTINCT FROM item.published_read_document
    OR replay_document IS DISTINCT FROM item.published_document
    OR receipt_document IS DISTINCT FROM item.published_receipt THEN
    RAISE EXCEPTION '0183 changed the old published questionnaire, exact replay, or receipt';
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 changed rows during legacy publication replay';
  END IF;

  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_contact_submit_v3(
    (context_row->>'app_user_id')::uuid,
    item.valid_submit_command_id,
    1,
    'contact.submit.v1',
    '0182-upgrade-device',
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
    RAISE EXCEPTION '0183 changed valid submit replay or command receipt: %', result_document;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 changed rows during valid submit replay';
  END IF;

  SELECT d.content INTO STRICT draft_document
  FROM app_data.contact_drafts AS d
  WHERE d.app_user_id = (context_row->>'app_user_id')::uuid
    AND d.draft_id = item.v2_draft_id;
  IF draft_document IS DISTINCT FROM item.v2_draft_payload THEN
    RAISE EXCEPTION '0183 changed the old v2 malformed draft content';
  END IF;
  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_draft_upsert_v2(
    (context_row->>'app_user_id')::uuid,
    item.v2_draft_command_id,
    1,
    'draft.upsert.v1',
    '0182-upgrade-device',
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
    RAISE EXCEPTION '0183 did not preserve old malformed v2 draft replay exactly: %', result_document;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 changed rows during v2 malformed draft duplicate replay';
  END IF;

  SELECT d.content INTO STRICT draft_document
  FROM app_data.contact_drafts AS d
  WHERE d.app_user_id = (context_row->>'app_user_id')::uuid
    AND d.draft_id = item.v3_draft_id;
  IF draft_document IS DISTINCT FROM item.v3_draft_payload THEN
    RAISE EXCEPTION '0183 changed the old v3 malformed draft content';
  END IF;
  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_draft_upsert_v3(
    (context_row->>'app_user_id')::uuid,
    item.v3_draft_command_id,
    1,
    'draft.upsert.v1',
    '0182-upgrade-device',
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
    RAISE EXCEPTION '0183 did not preserve old malformed v3 draft replay exactly: %', result_document;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 changed rows during v3 malformed draft duplicate replay';
  END IF;

  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_draft_upsert_v2(
    (context_row->>'app_user_id')::uuid, item.v2_draft_command_id, 1,
    'draft.upsert.v1', '0182-upgrade-device', item.v2_draft_id, 0,
    jsonb_set(item.v2_draft_payload, '{answers,0,value}', 'null'::jsonb)
  ) AS result_row;
  IF result_document->>'result_code' IS DISTINCT FROM 'rejected'
    OR result_document->>'failure_code' IS DISTINCT FROM 'answer_value_invalid:consent'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 replay bypassed validation of a changed draft payload: %', result_document;
  END IF;

  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_draft_upsert_v2(
    (context_row->>'app_user_id')::uuid, item.v2_draft_command_id, 1,
    'contact.submit.v1', '0182-upgrade-device', item.v2_draft_id, 0,
    item.v2_draft_payload
  ) AS result_row;
  IF result_document->>'result_code' IS DISTINCT FROM 'rejected'
    OR result_document->>'failure_code' IS DISTINCT FROM 'answer_value_invalid:consent'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0183 replay accepted a different command contract: %', result_document;
  END IF;

  fresh_payload := jsonb_set(
    item.valid_submit_payload || jsonb_build_object('contactId', 'post-0183-missing-value-contact'),
    '{answers}',
    jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'state', 'answered', 'type', 'boolean'
    ))
  );
  state_before := pg_temp.fixture_database_state();
  SELECT to_jsonb(result_row) INTO STRICT result_document
  FROM app_data.apply_contact_submit_v3(
    (context_row->>'app_user_id')::uuid,
    'post-0183-missing-value-submit',
    1,
    'contact.submit.v1',
    '0182-upgrade-device',
    'post-0183-missing-value-contact',
    0,
    fresh_payload
  ) AS result_row;
  IF result_document->>'result_code' IS DISTINCT FROM 'rejected'
    OR result_document->>'failure_code' IS DISTINCT FROM 'answer_value_invalid:consent'
    OR result_document->>'server_cursor' IS NOT NULL
    OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
    OR EXISTS (
      SELECT 1 FROM app_data.processed_commands AS command_row
      WHERE command_row.app_user_id = (context_row->>'app_user_id')::uuid
        AND command_row.command_id = 'post-0183-missing-value-submit'
    ) THEN
    RAISE EXCEPTION '0183 fresh missing value was not rejected without writes: %', result_document;
  END IF;
END
$function$;
