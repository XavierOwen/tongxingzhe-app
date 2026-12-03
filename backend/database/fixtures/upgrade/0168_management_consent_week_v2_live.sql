\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0168_management_region_weeks_v2' THEN
    RAISE EXCEPTION 'consent week upgrade requires the real 0168 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0168_consent_week_case (
  context jsonb NOT NULL,
  request_id uuid NOT NULL,
  snapshot_id uuid NOT NULL,
  receipt jsonb NOT NULL,
  report jsonb NOT NULL,
  calculation_cutoff timestamptz NOT NULL,
  calculation_document jsonb NOT NULL
);

DO $normal_v1_baseline$
DECLARE
  c jsonb;
  request_value uuid := gen_random_uuid();
  cutoff_value timestamptz;
  calculation_document jsonb;
  receipt jsonb;
  released_snapshot_id_value uuid;
  report jsonb;
BEGIN
  c := pg_temp.fixture_0164_seed('0168-consent-week-upgrade');
  cutoff_value := clock_timestamp();
  calculation_document := app_private.execute_management_follow_up_consent_ratio_report_v1(
    (c->>'actor')::uuid, (c->>'project')::uuid, c->>'zone', cutoff_value
  );
  IF calculation_document->>'report_version' IS DISTINCT FROM '1'
    OR calculation_document->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1' THEN
    RAISE EXCEPTION '0168 baseline did not produce an ordinary v1 consent report: %', calculation_document;
  END IF;

  receipt := app_private.release_management_follow_up_consent_ratio_report_snapshot_v1(
    request_value, (c->>'actor')::uuid, (c->>'project')::uuid,
    'contact_target_follow_up_consent_ratio_two_periods', 1
  );
  IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR receipt->>'released_snapshot_id' IS NULL THEN
    RAISE EXCEPTION '0168 normal trusted consent release was not approved_baseline: %', receipt;
  END IF;
  released_snapshot_id_value := (receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT report
  FROM app_private.management_report_snapshots AS snapshot_row
  WHERE snapshot_row.snapshot_id = released_snapshot_id_value;
  IF report->>'report_version' IS DISTINCT FROM '1'
    OR report->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1' THEN
    RAISE EXCEPTION '0168 trusted snapshot did not retain the legacy consent calendar: %', report;
  END IF;

  INSERT INTO public.fixture_0168_consent_week_case
  VALUES(c, request_value, released_snapshot_id_value, receipt, report, cutoff_value, calculation_document);
  PERFORM pg_temp.fixture_0164_read_replay(c, jsonb_build_array(jsonb_build_object(
    'family','consent','request',request_value,'snapshot',released_snapshot_id_value,
    'receipt',receipt,'report',report
  )));
END
$normal_v1_baseline$;

CREATE TABLE public.fixture_0168_consent_week_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row, procedure.proacl AS acl
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0168_consent_week_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

CREATE FUNCTION public.fixture_0168_consent_week_assert_upgrade()
RETURNS void LANGUAGE plpgsql AS $function$
DECLARE
  saved public.fixture_0168_consent_week_snapshot%ROWTYPE;
  item public.fixture_0168_consent_week_case%ROWTYPE;
  detail jsonb;
  replayed jsonb;
  before_read jsonb;
  after_read jsonb;
  access_key text := 'app_private.management_follow_up_consent_report_snapshot_access_events';
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0168_consent_week_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace,'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0168_consent_week_catalog) + 2
    OR to_regprocedure('app_private.build_management_follow_up_consent_ratio_report_v1(uuid,uuid,text,timestamptz,integer)') IS NULL
    OR to_regprocedure('app_private.execute_management_follow_up_consent_ratio_report_v2(uuid,uuid,timestamptz)') IS NULL
    OR EXISTS (
      SELECT 1 FROM public.fixture_0168_consent_week_catalog old
      LEFT JOIN pg_proc live ON live.oid = old.oid
      WHERE CASE
        WHEN old.oid = 'app_private.execute_management_follow_up_consent_ratio_report_v1(uuid,uuid,text,timestamptz)'::regprocedure
          THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(live) - 'prosrc'
            OR old.catalog_row->>'prosrc' IS NOT DISTINCT FROM live.prosrc
        WHEN old.oid = 'app_private.read_management_report_calendar_context_v2(uuid,timestamptz)'::regprocedure
          THEN old.catalog_row - 'proacl' IS DISTINCT FROM to_jsonb(live) - 'proacl'
            OR old.catalog_row->>'prosrc' IS DISTINCT FROM live.prosrc
            OR EXISTS (
              SELECT old_acl.grantee, old_acl.grantor, old_acl.privilege_type, old_acl.is_grantable
              FROM aclexplode(old.acl) AS old_acl
              EXCEPT
              SELECT live_acl.grantee, live_acl.grantor, live_acl.privilege_type, live_acl.is_grantable
              FROM aclexplode(live.proacl) AS live_acl
            )
            OR (SELECT count(*) FROM aclexplode(live.proacl))
              <> coalesce((SELECT count(*) FROM aclexplode(old.acl)), 0) + 1
            OR NOT EXISTS (
              SELECT 1 FROM aclexplode(live.proacl) AS added_acl
              WHERE added_acl.grantee = 'tongxingzhe_management_follow_up_consent_ratio_reader'::regrole
                AND added_acl.privilege_type = 'EXECUTE' AND NOT added_acl.is_grantable
            )
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(live) END
    ) THEN
    RAISE EXCEPTION '0168 to 0169 changed old catalog beyond the consent executor source and calendar bridge ACL';
  END IF;

  IF (SELECT count(*) FROM app_private.management_report_definitions) <>
      jsonb_array_length(saved.business_state->'app_private.management_report_definitions') + 1
    OR NOT (saved.business_state->'app_private.management_report_definitions') @>
      (SELECT coalesce(jsonb_agg(to_jsonb(definition)), '[]'::jsonb)
       FROM app_private.management_report_definitions AS definition
       WHERE NOT (definition.report_id='contact_target_follow_up_consent_ratio_two_periods' AND definition.report_version=2))
    OR NOT EXISTS (
      SELECT 1 FROM app_private.management_report_definitions
      WHERE report_id='contact_target_follow_up_consent_ratio_two_periods' AND report_version=2
        AND query_fingerprint='management-report:contact_target_follow_up_consent_ratio_two_periods:v2'
        AND period_boundary_id='iso_week_monday_v2'
    )
    OR (pg_temp.fixture_database_state()-'app_private.management_report_definitions')
      IS DISTINCT FROM (saved.business_state-'app_private.management_report_definitions') THEN
    RAISE EXCEPTION '0168 to 0169 changed old definition or business rows beyond the one v2 definition';
  END IF;

  SELECT * INTO STRICT item FROM public.fixture_0168_consent_week_case;
  before_read := pg_temp.fixture_database_state();
  IF app_private.execute_management_follow_up_consent_ratio_report_v1(
       (item.context->>'actor')::uuid, (item.context->>'project')::uuid,
       item.context->>'zone', item.calculation_cutoff
     ) IS DISTINCT FROM item.calculation_document THEN
    RAISE EXCEPTION '0168 ordinary v1 consent calculation changed after 0169';
  END IF;
  detail := app_private.read_authorized_management_follow_up_consent_report_snapshot_v1(
    (item.context->>'actor')::uuid, (item.context->>'project')::uuid, item.snapshot_id
  );
  replayed := app_private.release_management_follow_up_consent_ratio_report_snapshot_v1(
    item.request_id, (item.context->>'actor')::uuid, (item.context->>'project')::uuid,
    'contact_target_follow_up_consent_ratio_two_periods', 1
  );
  IF detail->>'result_status' IS DISTINCT FROM 'completed'
    OR detail->'protected_report' IS DISTINCT FROM item.report
    OR replayed IS DISTINCT FROM item.receipt THEN
    RAISE EXCEPTION '0168 trusted v1 detail or exact release replay changed after 0169';
  END IF;
  after_read := pg_temp.fixture_database_state();
  IF (before_read-ARRAY[access_key]) IS DISTINCT FROM (after_read-ARRAY[access_key])
    OR jsonb_array_length(after_read->access_key) <> jsonb_array_length(before_read->access_key)+1 THEN
    RAISE EXCEPTION '0168 frozen v1 read/replay changed rows beyond its single normal detail-read audit event';
  END IF;
END
$function$;
