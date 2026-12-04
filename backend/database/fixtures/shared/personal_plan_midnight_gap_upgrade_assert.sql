\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0174_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE original jsonb; live jsonb;
BEGIN
  IF (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0174_personal_plan_gap_catalog)
    OR EXISTS (
      SELECT 1 FROM public.fixture_0174_personal_plan_gap_catalog old
      LEFT JOIN pg_proc current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = 'app_data.personal_action_plan_cycle_start(timestamptz,text,integer)'::regprocedure
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current) END
    ) THEN
    RAISE EXCEPTION '0175 changed schema catalog beyond the existing cycle-start function body';
  END IF;
  SELECT catalog_row INTO STRICT original FROM public.fixture_0174_personal_plan_gap_catalog
  WHERE oid = 'app_data.personal_action_plan_cycle_start(timestamptz,text,integer)'::regprocedure;
  SELECT to_jsonb(procedure) INTO STRICT live FROM pg_proc procedure
  WHERE oid = 'app_data.personal_action_plan_cycle_start(timestamptz,text,integer)'::regprocedure;
  IF original->>'prosrc' = live->>'prosrc' THEN
    RAISE EXCEPTION '0175 did not update the existing cycle-start implementation';
  END IF;
END
$function$;

CREATE FUNCTION pg_temp.fixture_0174_assert_ordinary_state() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE saved record;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0174_personal_plan_gap_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0175 changed app_data/app_private rows or migration state unexpectedly';
  END IF;
  PERFORM pg_temp.fixture_0174_assert_catalog();
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0174_personal_plan_gap_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE item record; doc jsonb; result_doc jsonb; replay_doc jsonb; before_state jsonb;
BEGIN
  PERFORM pg_temp.fixture_0174_assert_ordinary_state();
  FOR item IN SELECT * FROM public.fixture_0174_personal_plan_gap_case ORDER BY kind LOOP
    IF item.kind = 'scheduled' THEN
      doc := app_data.read_personal_action_plan(
        (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
        (item.context->>'project_id')::uuid, '1919-03-31 04:45:00Z'
      );
      replay_doc := app_data.save_personal_action_plan(
        (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
        (item.context->>'project_id')::uuid, 1, 4, 'America/Toronto', 1,
        'gap-schedule-before', '1919-03-31 04:00:00Z'
      );
      IF doc#>>'{current,effective_from_utc}' IS DISTINCT FROM '1919-03-24T05:00:00+00:00'
        OR doc#>>'{pending,effective_from_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00'
        OR doc#>>'{progress,cycle_start_utc}' IS DISTINCT FROM '1919-03-24T05:00:00+00:00'
        OR doc#>>'{progress,cycle_until_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00'
        OR replay_doc->>'duplicate' IS DISTINCT FROM 'true'
        OR replay_doc->>'plan_id' IS DISTINCT FROM doc->>'plan_id'
        OR replay_doc#>>'{pending,effective_from_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00' THEN
        RAISE EXCEPTION '0175 changed the old effective time or broke the scheduled replay: %, %', doc, replay_doc;
      END IF;
    ELSIF item.kind = 'mutation-at-gap' THEN
      IF item.gap_document IS NULL
        OR item.gap_document#>>'{progress,cycle_start_utc}' IS NOT NULL
        OR item.gap_document#>>'{progress,cycle_until_utc}' IS NOT NULL
        OR item.gap_save_sqlstate IS DISTINCT FROM '23502' THEN
        RAISE EXCEPTION '0174 mutation baseline did not preserve the Toronto gap failure: %, %', item.gap_document, item.gap_save_sqlstate;
      END IF;
      doc := app_data.read_personal_action_plan(
        (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
        (item.context->>'project_id')::uuid, '1919-03-31 04:45:00Z'
      );
      IF doc#>>'{progress,cycle_start_utc}' IS DISTINCT FROM '1919-03-24T05:00:00+00:00'
        OR doc#>>'{progress,cycle_until_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00' THEN
        RAISE EXCEPTION '0175 did not repair the existing plan calendar at the gap: %', doc;
      END IF;
      before_state := pg_temp.fixture_database_state();
      result_doc := app_data.save_personal_action_plan(
        (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
        (item.context->>'project_id')::uuid, 1, 4, 'America/Toronto', 1,
        'gap-mutation', '1919-03-31 04:45:00Z'
      );
      IF result_doc#>>'{pending,effective_from_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00' THEN
        RAISE EXCEPTION '0175 mutation did not schedule at the repaired boundary: %', result_doc;
      END IF;
      before_state := pg_temp.fixture_database_state();
      replay_doc := app_data.save_personal_action_plan(
        (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
        (item.context->>'project_id')::uuid, 1, 4, 'America/Toronto', 1,
        'gap-mutation', '1919-03-31 04:45:00Z'
      );
      IF replay_doc IS DISTINCT FROM (result_doc || jsonb_build_object('duplicate', true, 'accepted_revision', 2))
        OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
        RAISE EXCEPTION '0175 did not preserve exact idempotent replay after repair: %, %', result_doc, replay_doc;
      END IF;
    ELSIF item.kind = 'fresh-at-gap' THEN
      result_doc := app_data.save_personal_action_plan(
        (item.context->>'app_user_id')::uuid, (item.context->>'workspace_id')::uuid,
        (item.context->>'project_id')::uuid, 0, 3, 'America/Toronto', 1,
        'gap-fresh-create', '1919-03-31 04:45:00Z'
      );
      IF result_doc->>'plan_id' IS NULL
        OR result_doc#>>'{progress,cycle_start_utc}' IS DISTINCT FROM '1919-03-24T05:00:00+00:00'
        OR result_doc#>>'{progress,cycle_until_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00' THEN
        RAISE EXCEPTION '0175 did not allow fresh plan creation at the repaired gap: %', result_doc;
      END IF;
    END IF;
  END LOOP;
END
$function$;
