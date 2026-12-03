\set ON_ERROR_STOP on

DO $check$
DECLARE
  archive pg_class%ROWTYPE;
  release_fn pg_proc%ROWTYPE;
  channel_owner oid;
BEGIN
  SELECT * INTO STRICT archive FROM pg_class
  WHERE oid = 'app_private.management_channel_week_v2_releases'::regclass;
  SELECT proowner INTO STRICT channel_owner FROM pg_proc
  WHERE oid = 'app_private.execute_management_contact_session_report_v2(uuid,timestamptz)'::regprocedure;

  IF archive.relkind <> 'r' OR archive.relowner <> channel_owner
    OR EXISTS (
      SELECT 1 FROM aclexplode(coalesce(archive.relacl, acldefault('r', archive.relowner))) AS acl
      WHERE acl.grantee <> archive.relowner
    )
    OR has_table_privilege('tongxingzhe_runtime', archive.oid,
      'SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER')
  THEN
    RAISE EXCEPTION 'channel calendar v2 archive is not owner-only';
  END IF;

  FOR release_fn IN SELECT * FROM pg_proc WHERE oid IN (
    'app_private.validate_management_channel_week_v2_document(jsonb)'::regprocedure,
    'app_private.assess_management_channel_week_v2_pair_release(jsonb,jsonb)'::regprocedure,
    'app_private.release_management_channel_week_v2(uuid,uuid,uuid)'::regprocedure
  ) LOOP
    IF release_fn.proowner <> channel_owner OR release_fn.prosecdef
      OR release_fn.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']
      OR release_fn.provolatile <> (CASE WHEN release_fn.proname = 'release_management_channel_week_v2'
        THEN 'v'::"char" ELSE 's'::"char" END)
      OR EXISTS (
        SELECT 1 FROM aclexplode(coalesce(release_fn.proacl, acldefault('f', release_fn.proowner))) AS acl
        WHERE acl.grantee <> release_fn.proowner
      )
      OR has_function_privilege('tongxingzhe_runtime', release_fn.oid, 'EXECUTE')
    THEN
      RAISE EXCEPTION 'channel calendar v2 function metadata drift: %', release_fn.oid::regprocedure;
    END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger WHERE tgrelid = archive.oid AND tgname = 'a_org_report_write_fence'
      AND tgfoid = 'app_private.require_active_organization_report_write_v1()'::regprocedure
      AND tgtype = 7 AND tgenabled = 'O'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_trigger WHERE tgrelid = archive.oid AND tgname = 'management_channel_week_v2_releases_immutable'
      AND tgfoid = 'app_private.reject_management_report_history_mutation()'::regprocedure
      AND tgtype = 27 AND tgenabled = 'O'
  ) THEN
    RAISE EXCEPTION 'channel calendar v2 archive guard triggers drifted';
  END IF;
END
$check$;
