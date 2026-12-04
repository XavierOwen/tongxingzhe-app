\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0180_questionnaire_question_ids_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE target_oid oid := 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;
BEGIN
  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0180_questionnaire_question_ids_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0180_questionnaire_question_ids_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = target_oid
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    ) THEN
    RAISE EXCEPTION '0181 changed the function catalog beyond questionnaire publication validation';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc AS procedure
    WHERE procedure.oid = target_oid
      AND procedure.prosrc LIKE '%item->>''question_id'' <> btrim(item->>''question_id'')%'
  ) THEN
    RAISE EXCEPTION '0181 question ID normalization validation is missing';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0180_questionnaire_question_ids_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0180_questionnaire_question_ids_snapshot%ROWTYPE;
  item public.fixture_0180_questionnaire_question_ids_case%ROWTYPE;
  context_row jsonb;
  read_document jsonb;
  replay_document jsonb;
  receipt_document jsonb;
  rejected boolean := false;
  rejected_state text;
  rejected_message text;
  corrected_definition jsonb;
  corrected_draft jsonb;
  corrected_publication jsonb;
  corrected_version_id uuid;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0180_questionnaire_question_ids_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0180_questionnaire_question_ids_case;
  context_row := item.context;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0181 changed existing app_data/app_private rows';
  END IF;
  PERFORM pg_temp.fixture_0180_questionnaire_question_ids_assert_catalog();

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
    2, item.request_id, 'Existing spaced question ID'
  ) AS p;
  SELECT to_jsonb(request_row) INTO STRICT receipt_document
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND request_row.request_id = item.request_id;

  IF read_document IS DISTINCT FROM item.published_read_document
    OR replay_document IS DISTINCT FROM item.published_document
    OR receipt_document IS DISTINCT FROM item.published_receipt
    OR read_document#>>'{questions,0,question_id}' IS DISTINCT FROM ' follow-up ' THEN
    RAISE EXCEPTION '0181 changed the old published definition, exact replay, or receipt';
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0181 changed rows during the legacy exact publication replay';
  END IF;

  SELECT d.draft INTO STRICT read_document
  FROM app_data.read_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid
  ) AS d;
  IF read_document IS DISTINCT FROM item.pending_draft THEN
    RAISE EXCEPTION '0181 changed the pending spaced-question-ID draft';
  END IF;

  BEGIN
    PERFORM * FROM app_data.publish_questionnaire_draft(
      (context_row->>'app_user_id')::uuid,
      (context_row->>'workspace_id')::uuid,
      (context_row->>'project_id')::uuid,
      (item.pending_draft->>'draft_id')::uuid,
      (item.pending_draft->>'revision')::integer,
      'post-0181-spaced-question-id',
      'Invalid spaced question ID'
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS rejected_state = RETURNED_SQLSTATE,
      rejected_message = MESSAGE_TEXT;
    rejected := true;
  END;
  IF NOT rejected OR rejected_state IS DISTINCT FROM '22023'
    OR rejected_message IS DISTINCT FROM 'invalid definition' THEN
    RAISE EXCEPTION '0181 did not reject a new spaced question ID with invalid definition: %, %',
      rejected_state, rejected_message;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state
    OR EXISTS (
      SELECT 1 FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
        AND request_row.request_id = 'post-0181-spaced-question-id'
    ) THEN
    RAISE EXCEPTION '0181 rejection changed rows or stored a publication receipt';
  END IF;

  corrected_definition := jsonb_set(
    item.pending_draft#>'{definition,questions}',
    '{0,question_id}', to_jsonb('follow-up'::text)
  );
  SELECT d.draft INTO STRICT corrected_draft
  FROM app_data.update_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid,
    (item.pending_draft->>'revision')::integer,
    corrected_definition
  ) AS d;
  SELECT p.publication INTO STRICT corrected_publication
  FROM app_data.publish_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid,
    (corrected_draft->>'revision')::integer,
    'post-0181-canonical-question-id',
    'Canonical question ID'
  ) AS p;
  corrected_version_id := (corrected_publication#>>'{summary,questionnaire_version_id}')::uuid;
  IF corrected_version_id IS NULL
    OR corrected_publication#>>'{questionnaire,questions,0,question_id}' IS DISTINCT FROM 'follow-up' THEN
    RAISE EXCEPTION '0181 did not permit editing and publishing the corrected question ID';
  END IF;
END
$function$;
