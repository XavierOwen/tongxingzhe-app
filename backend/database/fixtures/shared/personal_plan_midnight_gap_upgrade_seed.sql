\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0174_management_consent_week_v2_release' THEN
    RAISE EXCEPTION 'personal plan midnight-gap upgrade requires the real 0174 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0174_personal_plan_gap_case (
  kind text PRIMARY KEY,
  context jsonb NOT NULL,
  replay_document jsonb,
  gap_document jsonb,
  gap_save_sqlstate text
);

DO $ordinary_plans$
DECLARE
  c record;
  created jsonb;
  scheduled jsonb;
  replayed jsonb;
  gap_document jsonb;
  save_sqlstate text;
  gap_at constant timestamptz := '1919-03-31 04:45:00Z';
BEGIN
  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context(
    'https://synthetic-0174-personal-plan-gap.example.test', 'scheduled-plan'
  );
  PERFORM app_data.list_personal_project_contexts(
    'https://synthetic-0174-personal-plan-gap.example.test', 'scheduled-plan'
  );
  created := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 0, 3, 'America/Toronto', 1,
    'gap-create', '1919-03-24 05:00:00Z'
  );
  scheduled := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 1, 4, 'America/Toronto', 1,
    'gap-schedule-before', '1919-03-31 04:00:00Z'
  );
  replayed := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 1, 4, 'America/Toronto', 1,
    'gap-schedule-before', '1919-03-31 04:00:00Z'
  );
  gap_document := app_data.read_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, gap_at
  );
  IF created->>'plan_id' IS NULL OR gap_document IS NULL
    OR (created#>>'{progress,cycle_start_utc}')::timestamptz IS DISTINCT FROM '1919-03-24 05:00:00Z'
    OR scheduled#>>'{pending,effective_from_utc}' IS DISTINCT FROM '1919-03-31T05:00:00+00:00'
    OR replayed->>'duplicate' IS DISTINCT FROM 'true'
    OR replayed->>'plan_id' IS DISTINCT FROM scheduled->>'plan_id'
    OR (SELECT count(*) FROM app_data.personal_action_plan_versions
        WHERE plan_id = (created->>'plan_id')::uuid) <> 2 THEN
    RAISE EXCEPTION '0174 normal Toronto plan or pre-gap scheduled replay differs: %, %, %', created, scheduled, replayed;
  END IF;

  INSERT INTO public.fixture_0174_personal_plan_gap_case
  VALUES ('scheduled', to_jsonb(c), replayed, gap_document, NULL);

  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context(
    'https://synthetic-0174-personal-plan-gap.example.test', 'mutation-at-gap'
  );
  PERFORM app_data.list_personal_project_contexts(
    'https://synthetic-0174-personal-plan-gap.example.test', 'mutation-at-gap'
  );
  created := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 0, 3, 'America/Toronto', 1,
    'gap-mutation-create', '1919-03-24 05:00:00Z'
  );
  gap_document := app_data.read_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, gap_at
  );
  BEGIN
    PERFORM app_data.save_personal_action_plan(
      c.app_user_id, c.workspace_id, c.project_id, 1, 4, 'America/Toronto', 1,
      'gap-mutation', gap_at
    );
    save_sqlstate := 'unexpected-success';
  EXCEPTION WHEN not_null_violation THEN
    GET STACKED DIAGNOSTICS save_sqlstate = RETURNED_SQLSTATE;
  END;
  IF gap_document#>>'{progress,cycle_start_utc}' IS NOT NULL
    OR gap_document#>>'{progress,cycle_until_utc}' IS NOT NULL
    OR save_sqlstate IS DISTINCT FROM '23502' THEN
    RAISE EXCEPTION '0174 did not reproduce the Toronto midnight-gap mutation failure: %, %', gap_document, save_sqlstate;
  END IF;
  INSERT INTO public.fixture_0174_personal_plan_gap_case
  VALUES ('mutation-at-gap', to_jsonb(c), NULL, gap_document, save_sqlstate);

  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context(
    'https://synthetic-0174-personal-plan-gap.example.test', 'fresh-at-gap'
  );
  PERFORM app_data.list_personal_project_contexts(
    'https://synthetic-0174-personal-plan-gap.example.test', 'fresh-at-gap'
  );
  BEGIN
    PERFORM app_data.save_personal_action_plan(
      c.app_user_id, c.workspace_id, c.project_id, 0, 3, 'America/Toronto', 1,
      'gap-fresh-create', gap_at
    );
    save_sqlstate := 'unexpected-success';
  EXCEPTION WHEN not_null_violation THEN
    GET STACKED DIAGNOSTICS save_sqlstate = RETURNED_SQLSTATE;
  END;
  IF save_sqlstate IS DISTINCT FROM '23502' THEN
    RAISE EXCEPTION '0174 did not reproduce fresh Toronto plan creation failure: %', save_sqlstate;
  END IF;
  INSERT INTO public.fixture_0174_personal_plan_gap_case
  VALUES ('fresh-at-gap', to_jsonb(c), NULL, NULL, save_sqlstate);
END
$ordinary_plans$;

CREATE TABLE public.fixture_0174_personal_plan_gap_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0174_personal_plan_gap_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;
