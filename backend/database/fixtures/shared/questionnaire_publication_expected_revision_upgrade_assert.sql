\set ON_ERROR_STOP on
\ir database_state.sql

CREATE OR REPLACE FUNCTION public.fixture_0184_questionnaire_revision_assert_upgrade()
RETURNS void LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0184_questionnaire_expected_revision_snapshot%ROWTYPE;
  item public.fixture_0184_questionnaire_expected_revision_case%ROWTYPE;
  context_row jsonb;
  read_document jsonb;
  replay_document jsonb;
  null_revision_replay jsonb;
  receipt_document jsonb;
  after_state jsonb;
  target_oid oid := 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0184_questionnaire_expected_revision_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0184_questionnaire_expected_revision_case;
  context_row := item.context;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0185 changed existing app_data/app_private rows';
  END IF;

  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0184_questionnaire_expected_revision_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0184_questionnaire_expected_revision_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = target_oid
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
          OR old.catalog_row->>'prosrc' IS NOT DISTINCT FROM current.prosrc
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    ) THEN
    RAISE EXCEPTION '0185 changed function catalog beyond the questionnaire publication body';
  END IF;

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
    item.published_revision, item.request_id, 'Existing valid publication'
  ) AS p;
  SELECT p.publication INTO STRICT null_revision_replay
  FROM app_data.publish_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    item.published_draft_id,
    NULL, item.request_id, 'Existing valid publication'
  ) AS p;
  SELECT to_jsonb(request_row) INTO STRICT receipt_document
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = (context_row->>'app_user_id')::uuid
    AND request_row.request_id = item.request_id;

  IF read_document IS DISTINCT FROM item.published_document->'questionnaire'
    OR replay_document IS DISTINCT FROM item.published_document
    OR null_revision_replay IS DISTINCT FROM item.published_document
    OR receipt_document IS DISTINCT FROM item.published_receipt THEN
    RAISE EXCEPTION '0185 changed the historical publication read, receipt, or compatible exact replay';
  END IF;

  SELECT d.draft INTO STRICT read_document
  FROM app_data.read_questionnaire_draft(
    (context_row->>'app_user_id')::uuid,
    (context_row->>'workspace_id')::uuid,
    (context_row->>'project_id')::uuid,
    (item.pending_draft->>'draft_id')::uuid
  ) AS d;
  IF read_document IS DISTINCT FROM item.pending_draft THEN
    RAISE EXCEPTION '0185 changed the existing pending questionnaire draft';
  END IF;

  after_state := pg_temp.fixture_database_state();
  IF after_state IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0185 changed rows while reading or replaying the historical publication';
  END IF;
END
$function$;
