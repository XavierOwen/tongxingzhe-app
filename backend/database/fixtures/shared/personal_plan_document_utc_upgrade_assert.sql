\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0176_plan_document_utc_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE signature regprocedure; original jsonb; live jsonb;
BEGIN
  IF (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0176_personal_plan_document_utc_catalog)
    OR EXISTS (
      SELECT 1 FROM public.fixture_0176_personal_plan_document_utc_catalog old
      LEFT JOIN pg_proc current ON current.oid = old.oid
      WHERE CASE WHEN old.oid IN (
        'app_data.personal_action_plan_document(uuid,timestamptz)'::regprocedure,
        'app_data.personal_action_reminder_document(uuid)'::regprocedure
      )
        THEN old.catalog_row - 'proconfig' IS DISTINCT FROM to_jsonb(current) - 'proconfig'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current) END
    ) THEN
    RAISE EXCEPTION '0177 changed the function catalog beyond personal plan document settings';
  END IF;
  FOREACH signature IN ARRAY ARRAY[
    'app_data.personal_action_plan_document(uuid,timestamptz)'::regprocedure,
    'app_data.personal_action_reminder_document(uuid)'::regprocedure
  ] LOOP
    SELECT catalog_row INTO STRICT original FROM public.fixture_0176_personal_plan_document_utc_catalog
    WHERE oid = signature;
    SELECT to_jsonb(procedure) INTO STRICT live FROM pg_proc procedure WHERE oid = signature;
    IF original->>'prosrc' IS DISTINCT FROM live->>'prosrc'
      OR live->'proconfig' IS DISTINCT FROM jsonb_build_array('search_path=pg_catalog, app_data', 'TimeZone=UTC') THEN
      RAISE EXCEPTION '0177 did not preserve document implementation/search path while setting UTC: %, %', signature, live->'proconfig';
    END IF;
  END LOOP;
END
$function$;

CREATE FUNCTION pg_temp.fixture_0176_plan_document_utc_assert_ordinary_state() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE saved record;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0176_personal_plan_document_utc_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0177 changed old app_data/app_private rows unexpectedly';
  END IF;
  PERFORM pg_temp.fixture_0176_plan_document_utc_assert_catalog();
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0176_personal_plan_document_utc_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE item record; reminder record; read_document jsonb; replay_document jsonb; version_row record; version_time timestamptz; caller_timezone text;
BEGIN
  PERFORM pg_temp.fixture_0176_plan_document_utc_assert_ordinary_state();
  SELECT * INTO STRICT item FROM public.fixture_0176_personal_plan_document_utc_case;
  SELECT * INTO STRICT version_row FROM app_data.personal_action_plan_versions
  WHERE plan_id = (item.created_document->>'plan_id')::uuid AND revision_number = 1;

  IF version_row.effective_from_utc IS DISTINCT FROM
       (item.created_document#>>'{current,effective_from_utc}')::timestamptz
    OR version_row.requested_at_utc IS DISTINCT FROM item.requested_at_utc THEN
    RAISE EXCEPTION '0177 changed old plan persisted UTC/microsecond timestamps: %, %',
      version_row.effective_from_utc, version_row.requested_at_utc;
  END IF;

  PERFORM set_config('TimeZone', 'Asia/Kathmandu', true);
  read_document := app_data.read_personal_action_plan(
    (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
    (item.context->>'project_id')::uuid, item.read_at_utc
  );
  caller_timezone := current_setting('TimeZone');
  IF read_document IS DISTINCT FROM item.utc_read_document
    OR caller_timezone IS DISTINCT FROM 'Asia/Kathmandu' THEN
    RAISE EXCEPTION '0177 read changed UTC JSON or caller time zone: %, %', read_document, caller_timezone;
  END IF;

  replay_document := app_data.save_personal_action_plan(
    (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
    (item.context->>'project_id')::uuid, 0, 3, 'UTC', 1,
    item.request_id, item.requested_at_utc
  );
  caller_timezone := current_setting('TimeZone');
  IF replay_document IS DISTINCT FROM item.utc_replay_document
    OR caller_timezone IS DISTINCT FROM 'Asia/Kathmandu' THEN
    RAISE EXCEPTION '0177 exact request replay changed UTC JSON or caller time zone: %, %', replay_document, caller_timezone;
  END IF;

  SELECT * INTO STRICT reminder FROM public.fixture_0176_personal_reminder_document_utc_case;
  SELECT requested_at_utc INTO STRICT version_time FROM app_data.personal_action_reminder_versions
  WHERE reminder_id = (reminder.utc_create_document->>'reminder_id')::uuid AND revision_number = 1;
  IF version_time IS DISTINCT FROM reminder.requested_at_utc THEN
    RAISE EXCEPTION '0177 changed reminder microsecond persistence: %', version_time;
  END IF;
  read_document := app_data.read_personal_action_reminder(
    (reminder.context->>'app_user_id')::uuid, (reminder.context->>'workspace_id')::uuid,
    (reminder.context->>'project_id')::uuid
  );
  caller_timezone := current_setting('TimeZone');
  IF read_document IS DISTINCT FROM reminder.utc_read_document
    OR caller_timezone IS DISTINCT FROM 'Asia/Kathmandu' THEN
    RAISE EXCEPTION '0177 reminder read changed UTC JSON or caller time zone: %, %', read_document, caller_timezone;
  END IF;
  replay_document := app_data.save_personal_action_reminder(
    (reminder.context->>'app_user_id')::uuid, (reminder.context->>'workspace_id')::uuid,
    (reminder.context->>'project_id')::uuid, 0, 600,
    reminder.request_id, reminder.requested_at_utc
  );
  caller_timezone := current_setting('TimeZone');
  IF replay_document IS DISTINCT FROM reminder.utc_replay_document
    OR caller_timezone IS DISTINCT FROM 'Asia/Kathmandu' THEN
    RAISE EXCEPTION '0177 exact reminder replay changed UTC JSON or caller time zone: %, %', replay_document, caller_timezone;
  END IF;
END
$function$;
