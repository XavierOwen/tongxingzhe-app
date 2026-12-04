\set ON_ERROR_STOP on
\ir database_state.sql

CREATE OR REPLACE FUNCTION public.fixture_0171_original_region_week_release_assert_upgrade()
RETURNS void LANGUAGE plpgsql AS $function$
DECLARE
  saved public.fixture_0171_original_region_week_release_snapshot%ROWTYPE;
  item public.fixture_0171_original_region_week_release_case%ROWTYPE;
  before_read jsonb;
  after_read jsonb;
  detail jsonb;
  replayed jsonb;
  access_key text := 'app_private.management_original_region_report_snapshot_access_events';
  archive_key text := 'app_private.management_original_region_week_v2_releases';
  new_purge_function_oids oid[] := ARRAY[
    'app_private.organization_purge_request_completed_v1(text,uuid)'::regprocedure::oid,
    'app_private.organization_purge_requests_v1(uuid)'::regprocedure::oid,
    'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure::oid
  ];
  table_oid oid;
  after_state jsonb;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0171_original_region_week_release_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace,'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0171_original_region_week_release_catalog) + 3
    OR to_regprocedure('app_private.release_management_original_region_week_v2(uuid,uuid,uuid)') IS NULL
    OR to_regprocedure('app_private.validate_management_original_region_week_v2_document(jsonb)') IS NULL
    OR to_regprocedure('app_private.assess_management_original_region_week_v2_pair_release(jsonb,jsonb)') IS NULL
    OR EXISTS (
      SELECT 1 FROM public.fixture_0171_original_region_week_release_catalog old
      LEFT JOIN pg_proc live ON live.oid=old.oid
      WHERE CASE WHEN old.oid=ANY(new_purge_function_oids)
        THEN old.catalog_row-'prosrc' IS DISTINCT FROM to_jsonb(live)-'prosrc'
          OR old.catalog_row->>'prosrc' IS NOT DISTINCT FROM live.prosrc
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(live) END
    ) THEN
    RAISE EXCEPTION '0171 to 0172 changed old catalog outside the three guarded purge-function extensions or omitted private v2 functions';
  END IF;

  table_oid := to_regclass('app_private.management_original_region_week_v2_releases');
  IF table_oid IS NULL
    OR (SELECT count(*) FROM app_private.management_original_region_week_v2_releases) <> 0
    OR has_table_privilege('tongxingzhe_runtime', table_oid, 'SELECT')
    OR has_table_privilege('tongxingzhe_runtime', table_oid, 'INSERT')
    OR EXISTS (
      SELECT 1 FROM pg_class c
      CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) privilege
      WHERE c.oid=table_oid AND privilege.grantee=0
    )
    OR (SELECT count(*) FROM pg_trigger WHERE tgrelid=table_oid AND NOT tgisinternal) <> 2
    OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=table_oid
      AND tgname='a_org_report_write_fence' AND tgenabled='O')
    OR NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=table_oid
      AND tgname='management_original_region_week_v2_releases_immutable' AND tgenabled='O') THEN
    RAISE EXCEPTION '0172 original-region v2 archive table is missing, accessible to runtime/public, populated, or missing its guards';
  END IF;
  IF NOT EXISTS (
      SELECT 1 FROM pg_constraint
      WHERE conrelid='app_private.management_report_release_request_claims'::regclass
        AND conname='management_report_release_request_claims_family_check'
        AND pg_get_constraintdef(oid) LIKE '%original_region_management_report_week_v2_release%'
    ) OR NOT EXISTS (
      SELECT 1 FROM pg_constraint
      WHERE conrelid='app_private.organization_purge_request_tombstones'::regclass
        AND conname='organization_purge_request_tombstones_claim_family_check'
        AND pg_get_constraintdef(oid) LIKE '%original_region_management_report_week_v2_release%'
    ) THEN
    RAISE EXCEPTION '0172 shared release claim and purge tombstone families do not admit the v2 original-region release';
  END IF;
  IF has_function_privilege('tongxingzhe_runtime','app_private.release_management_original_region_week_v2(uuid,uuid,uuid)','EXECUTE')
    OR has_function_privilege('tongxingzhe_runtime','app_private.validate_management_original_region_week_v2_document(jsonb)','EXECUTE')
    OR has_function_privilege('tongxingzhe_runtime','app_private.assess_management_original_region_week_v2_pair_release(jsonb,jsonb)','EXECUTE')
    OR EXISTS (
      SELECT 1 FROM pg_proc p
      CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) privilege
      WHERE p.oid IN (
        'app_private.release_management_original_region_week_v2(uuid,uuid,uuid)'::regprocedure,
        'app_private.validate_management_original_region_week_v2_document(jsonb)'::regprocedure,
        'app_private.assess_management_original_region_week_v2_pair_release(jsonb,jsonb)'::regprocedure
      ) AND privilege.grantee=0
    ) THEN
    RAISE EXCEPTION '0172 private original-region v2 functions expose PUBLIC or runtime execution';
  END IF;

  -- 0168 already contains the independent original-region v2 definition.
  -- Preserve every pre-upgrade business row; the archive relation is new and empty.
  after_state := pg_temp.fixture_database_state();
  IF (after_state-archive_key) IS DISTINCT FROM saved.business_state
    OR NOT EXISTS (
      SELECT 1 FROM app_private.management_report_definitions
      WHERE report_id='contact_sessions_by_original_region_two_periods' AND report_version=2
        AND query_fingerprint='management-report:contact_sessions_by_original_region_two_periods:v2'
        AND period_boundary_id='iso_week_monday_v2'
    ) THEN
    RAISE EXCEPTION '0171 to 0172 changed old business rows or lost the existing original-region v2 definition';
  END IF;

  SELECT * INTO STRICT item FROM public.fixture_0171_original_region_week_release_case;
  before_read := pg_temp.fixture_database_state();
  IF app_private.execute_management_original_region_contact_session_report_v1(
       (item.context->>'project')::uuid, item.context->>'zone', item.calculation_cutoff
     ) IS DISTINCT FROM item.calculation_document THEN
    RAISE EXCEPTION '0171 ordinary v1 original-region calculation changed after 0172';
  END IF;
  detail := app_private.read_authorized_management_original_region_report_snapshot_v1(
    (item.context->>'actor')::uuid,(item.context->>'project')::uuid,item.snapshot_id
  );
  replayed := app_private.release_management_original_region_report_snapshot_v1(
    item.request_id,(item.context->>'actor')::uuid,(item.context->>'project')::uuid,
    'contact_sessions_by_original_region_two_periods',1
  );
  IF detail->>'result_status' IS DISTINCT FROM 'completed'
    OR detail->'protected_report' IS DISTINCT FROM item.report
    OR replayed IS DISTINCT FROM item.receipt THEN
    RAISE EXCEPTION '0171 frozen original-region v1 detail or exact release replay changed after 0172';
  END IF;
  after_read := pg_temp.fixture_database_state();
  IF (before_read-ARRAY[access_key]) IS DISTINCT FROM (after_read-ARRAY[access_key])
    OR jsonb_array_length(after_read->access_key) <> jsonb_array_length(before_read->access_key)+1 THEN
    RAISE EXCEPTION '0171 frozen v1 read/replay changed rows beyond its single normal detail-read audit event';
  END IF;
END
$function$;
