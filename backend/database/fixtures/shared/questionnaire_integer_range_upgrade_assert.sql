\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0177_questionnaire_integer_range_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE target_oid oid := 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;
BEGIN
  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0177_questionnaire_integer_range_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0177_questionnaire_integer_range_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = target_oid
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    ) THEN
    RAISE EXCEPTION '0178 changed the function catalog beyond questionnaire publication validation';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc AS procedure
    WHERE procedure.oid = target_oid
      AND procedure.prosrc LIKE '%ceil((item->>''minimum'')::numeric) > floor((item->>''maximum'')::numeric)%'
  ) THEN
    RAISE EXCEPTION '0178 integer range publication check is missing';
  END IF;

  IF (SELECT count(*) FROM pg_constraint
      WHERE connamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0177_questionnaire_integer_range_constraints)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0177_questionnaire_integer_range_constraints AS old
      LEFT JOIN pg_constraint AS current ON current.oid = old.oid
      WHERE old.catalog_row IS DISTINCT FROM to_jsonb(current)
    ) THEN
    RAISE EXCEPTION '0178 changed app_data/app_private table constraints';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0177_questionnaire_integer_range_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0177_questionnaire_integer_range_snapshot%ROWTYPE;
  item public.fixture_0177_questionnaire_integer_range_case%ROWTYPE;
  context_row jsonb;
  read_document jsonb;
  replay_document jsonb;
  rejected boolean := false;
  rejected_state text;
  rejected_message text;
  before_revision integer;
  corrected_definition jsonb;
  corrected_draft jsonb;
  corrected_publication jsonb;
  corrected_version_id uuid;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0177_questionnaire_integer_range_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0177_questionnaire_integer_range_case;
  context_row := item.context;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0178 changed existing app_data/app_private rows';
  END IF;
  PERFORM pg_temp.fixture_0177_questionnaire_integer_range_assert_catalog();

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
    2, item.request_id, 'Existing integer range'
  ) AS p;

  IF read_document IS DISTINCT FROM item.published_read_document
    OR replay_document IS DISTINCT FROM item.published_document THEN
    RAISE EXCEPTION '0178 changed an old published questionnaire read or exact replay';
  END IF;

  SELECT d.draft INTO STRICT read_document
  FROM app_data.read_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid
  ) AS d;
  IF read_document IS DISTINCT FROM item.pending_draft THEN
    RAISE EXCEPTION '0178 changed the existing invalid-range draft';
  END IF;

  BEGIN
    PERFORM * FROM app_data.publish_questionnaire_draft(
      (context_row->>'app_user_id')::uuid,
      (context_row->>'workspace_id')::uuid,
      (context_row->>'project_id')::uuid,
      (item.pending_draft->>'draft_id')::uuid,
      (item.pending_draft->>'revision')::integer,
      'post-0178-impossible-integer-range',
      'Impossible integer range'
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS rejected_state = RETURNED_SQLSTATE,
      rejected_message = MESSAGE_TEXT;
    rejected := true;
  END;
  IF NOT rejected OR rejected_state IS DISTINCT FROM '22023'
    OR rejected_message IS DISTINCT FROM 'invalid definition' THEN
    RAISE EXCEPTION '0178 did not reject an impossible integer range with invalid definition: %, %',
      rejected_state, rejected_message;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state
    OR EXISTS (
      SELECT 1 FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
        AND request_row.request_id = 'post-0178-impossible-integer-range'
    ) THEN
    RAISE EXCEPTION '0178 rejection changed rows or stored a publication receipt';
  END IF;

  before_revision := (item.pending_draft->>'revision')::integer;
  corrected_definition := jsonb_set(
    jsonb_set(item.pending_draft#>'{definition,questions}', '{0,minimum}', '0'::jsonb),
    '{0,maximum}', '1'::jsonb
  );
  SELECT d.draft INTO STRICT corrected_draft
  FROM app_data.update_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid,
    before_revision,
    corrected_definition
  ) AS d;
  SELECT p.publication INTO STRICT corrected_publication
  FROM app_data.publish_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid,
    (corrected_draft->>'revision')::integer,
    'post-0178-corrected-integer-range',
    'Corrected integer range'
  ) AS p;
  corrected_version_id := (corrected_publication#>>'{summary,questionnaire_version_id}')::uuid;
  IF corrected_version_id IS NULL
    OR NOT EXISTS (
      SELECT 1 FROM app_data.questionnaire_questions AS question
      WHERE question.questionnaire_version_id = corrected_version_id
        AND question.question_id = 'integer_count'
        AND question.number_kind = 'integer'
        AND question.minimum = 0
        AND question.maximum = 1
    ) THEN
    RAISE EXCEPTION '0178 corrected draft could not be published with its integer range';
  END IF;
END
$function$;
