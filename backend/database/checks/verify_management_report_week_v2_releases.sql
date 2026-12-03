\set ON_ERROR_STOP on

DO $check$
DECLARE
  family record;
  archive pg_class%ROWTYPE;
  release_fn pg_proc%ROWTYPE;
  expected_owner oid;
  release_proc regprocedure;
  validate_proc regprocedure;
  assess_proc regprocedure;
BEGIN
  SELECT proowner INTO STRICT expected_owner FROM pg_proc
  WHERE oid = 'app_private.execute_management_contact_session_report_v2(uuid,timestamptz)'::regprocedure;

  FOR family IN
    SELECT * FROM (VALUES
      ('management_channel_week_v2_releases', 'channel_week_v2'),
      ('management_interest_week_v2_releases', 'interest_week_v2'),
      ('management_original_region_week_v2_releases', 'original_region_week_v2'),
      ('management_current_city_week_v2_releases', 'current_city_week_v2'),
      ('management_consent_week_v2_releases', 'consent_week_v2')
    ) AS expected(relation_name, contract_name)
  LOOP
    SELECT * INTO STRICT archive FROM pg_class
    WHERE oid = format('app_private.%I', family.relation_name)::regclass;
    release_proc := format('app_private.release_management_%s(uuid,uuid,uuid)', family.contract_name)::regprocedure;
    validate_proc := format('app_private.validate_management_%s_document(jsonb)', family.contract_name)::regprocedure;
    assess_proc := format('app_private.assess_management_%s_pair_release(jsonb,jsonb)', family.contract_name)::regprocedure;

    IF archive.relkind <> 'r' OR archive.relowner <> expected_owner
      OR EXISTS (
        SELECT 1 FROM aclexplode(coalesce(archive.relacl, acldefault('r', archive.relowner))) AS acl
        WHERE acl.grantee <> archive.relowner
      )
      OR has_table_privilege('tongxingzhe_runtime', archive.oid,
        'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
    THEN
      RAISE EXCEPTION 'calendar v2 archive is not owner-only: %', archive.oid::regclass;
    END IF;

    FOR release_fn IN SELECT * FROM pg_proc WHERE oid IN (release_proc, validate_proc, assess_proc)
    LOOP
      IF release_fn.proowner <> expected_owner OR release_fn.prosecdef
        OR release_fn.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']
        OR release_fn.provolatile <> (CASE WHEN release_fn.oid = release_proc THEN 'v'::"char" ELSE 's'::"char" END)
        OR EXISTS (
          SELECT 1 FROM aclexplode(coalesce(release_fn.proacl, acldefault('f', release_fn.proowner))) AS acl
          WHERE acl.grantee <> release_fn.proowner
        )
        OR has_function_privilege('tongxingzhe_runtime', release_fn.oid, 'EXECUTE')
      THEN
        RAISE EXCEPTION 'calendar v2 function metadata drift: %', release_fn.oid::regprocedure;
      END IF;
    END LOOP;

    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger WHERE tgrelid = archive.oid AND tgname = 'a_org_report_write_fence'
        AND tgfoid = 'app_private.require_active_organization_report_write_v1()'::regprocedure
        AND tgtype = 7 AND tgenabled = 'O'
    ) OR NOT EXISTS (
      SELECT 1 FROM pg_trigger WHERE tgrelid = archive.oid AND tgname = family.relation_name || '_immutable'
        AND tgfoid = 'app_private.reject_management_report_history_mutation()'::regprocedure
        AND tgtype = 27 AND tgenabled = 'O'
    ) THEN
      RAISE EXCEPTION 'calendar v2 archive guard triggers drifted: %', archive.oid::regclass;
    END IF;
  END LOOP;
END
$check$;
