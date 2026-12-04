\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0178_questionnaire_publication_note_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE target_oid oid := 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;
BEGIN
  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0178_questionnaire_publication_note_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0178_questionnaire_publication_note_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = target_oid
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    ) THEN
    RAISE EXCEPTION '0179 changed the function catalog beyond questionnaire publication';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc AS procedure
    WHERE procedure.oid = target_oid
      AND procedure.prosrc LIKE '%normalized_note IS NULL%'
      AND procedure.prosrc LIKE '%MESSAGE = ''invalid publication''%'
  ) THEN
    RAISE EXCEPTION '0179 publication note validation is missing';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0178_questionnaire_publication_note_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0178_questionnaire_publication_note_snapshot%ROWTYPE;
  item public.fixture_0178_questionnaire_publication_note_case%ROWTYPE;
  context_row jsonb;
  read_document jsonb;
  replay_document jsonb;
  receipt_document jsonb;
  rejected boolean := false;
  rejected_state text;
  rejected_message text;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0178_questionnaire_publication_note_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0178_questionnaire_publication_note_case;
  context_row := item.context;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0179 changed existing app_data/app_private rows';
  END IF;
  PERFORM pg_temp.fixture_0178_questionnaire_publication_note_assert_catalog();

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
    2, item.request_id, NULL
  ) AS p;
  SELECT to_jsonb(request_row) INTO STRICT receipt_document
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND request_row.request_id = item.request_id;

  IF read_document IS DISTINCT FROM item.published_read_document
    OR replay_document IS DISTINCT FROM item.published_document
    OR receipt_document IS DISTINCT FROM item.published_receipt
    OR (SELECT publication_note FROM app_data.questionnaire_versions
        WHERE questionnaire_version_id = item.published_version_id) IS NOT NULL
    OR NOT (item.published_document#>>'{summary,is_current}')::boolean THEN
    RAISE EXCEPTION '0179 changed old published null-note document, current state, or exact receipt replay';
  END IF;

  SELECT d.draft INTO STRICT read_document
  FROM app_data.read_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid
  ) AS d;
  IF read_document IS DISTINCT FROM item.pending_draft THEN
    RAISE EXCEPTION '0179 changed the existing pending questionnaire draft';
  END IF;

  BEGIN
    PERFORM * FROM app_data.publish_questionnaire_draft(
      (context_row->>'app_user_id')::uuid,
      (context_row->>'workspace_id')::uuid,
      (context_row->>'project_id')::uuid,
      (item.pending_draft->>'draft_id')::uuid,
      (item.pending_draft->>'revision')::integer,
      'post-0179-null-publication-note', NULL
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS rejected_state = RETURNED_SQLSTATE,
      rejected_message = MESSAGE_TEXT;
    rejected := true;
  END;
  IF NOT rejected OR rejected_state IS DISTINCT FROM '22023'
    OR rejected_message IS DISTINCT FROM 'invalid publication' THEN
    RAISE EXCEPTION '0179 did not reject a new null-note publication with invalid publication: %, %',
      rejected_state, rejected_message;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state
    OR EXISTS (
      SELECT 1 FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
        AND request_row.request_id = 'post-0179-null-publication-note'
    ) THEN
    RAISE EXCEPTION '0179 rejection changed rows or stored a publication receipt';
  END IF;
END
$function$;
