\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?check_0229_scope}
CREATE TEMP TABLE actor_0221 AS SELECT app_user_id,cycle,subject FROM public.fixture_0229_scope;
CREATE TEMP TABLE organization_0222 AS SELECT organization_workspace_id FROM public.fixture_0229_scope;
CREATE TEMP TABLE followup_0230_org2 AS SELECT second_organization_workspace_id AS organization_workspace_id FROM public.fixture_0229_scope;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0230_due_organization_followup_scope'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT saved FROM public.fixture_0229_scope)
  THEN RAISE EXCEPTION '0230 changed 0229 stored facts'; END IF;
END
$upgrade$;
\else
\if :{?seed_0229_scope}
\set subject_0230 'upgrade-0230-followup-scope'
\else
\set subject_0230 'fresh-0230-followup-scope'
\endif
\set subject_0222 :subject_0230
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0230_due_organization_followup_scope.sql
DO $request$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$request$;
\if :{?seed_0229_scope}
DO $seed$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0229_due_organization_author_scope'
  THEN RAISE EXCEPTION '0230 upgrade seed requires 0229 baseline'; END IF;
END
$seed$;
CREATE TABLE public.fixture_0229_scope AS
SELECT a.*,(SELECT organization_workspace_id FROM organization_0222) AS organization_workspace_id,
       (SELECT organization_workspace_id FROM followup_0230_org2) AS second_organization_workspace_id,
       pg_temp.fixture_database_state() AS saved
FROM actor_0221 a;
COMMIT;
\quit
\endif
\endif

DO $scope$
DECLARE
  a record;
  actual jsonb;
  replay jsonb;
  saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF has_function_privilege('tongxingzhe_runtime',
      'app_private.due_organization_followup_scope_v1(uuid,uuid)'::regprocedure,'EXECUTE')
    OR (SELECT proconfig FROM pg_proc WHERE oid='app_private.due_organization_followup_scope_v1(uuid,uuid)'::regprocedure)
      IS DISTINCT FROM ARRAY['search_path=pg_catalog']
  THEN RAISE EXCEPTION '0230 scope function ACL or search_path'; END IF;

  BEGIN
    PERFORM * FROM app_private.due_organization_followup_scope_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0230 accepted before expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'account expiry not due' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0230 pre-due query changed facts'; END IF;

  SET CONSTRAINTS ALL DEFERRED;
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE app_user_id=a.app_user_id;
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE request_id=a.cycle;
  SET LOCAL session_replication_role=origin;
  SELECT jsonb_agg(jsonb_build_object('organization_workspace_id',organization_workspace_id,
       'reference_kind',reference_kind,'reference_count',reference_count)
       ORDER BY organization_workspace_id,reference_kind)
    INTO actual FROM app_private.due_organization_followup_scope_v1(a.app_user_id,a.cycle);
  SELECT jsonb_agg(jsonb_build_object('organization_workspace_id',organization_workspace_id,
       'reference_kind',reference_kind,'reference_count',reference_count)
       ORDER BY organization_workspace_id,reference_kind)
    INTO replay FROM app_private.due_organization_followup_scope_v1(a.app_user_id,a.cycle);
  IF actual IS DISTINCT FROM replay OR actual IS DISTINCT FROM (
    SELECT jsonb_agg(jsonb_build_object('organization_workspace_id',workspace_id,
      'reference_kind',kind,'reference_count',n) ORDER BY workspace_id,kind)
    FROM (VALUES
      ((SELECT organization_workspace_id FROM organization_0222),'access_event',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'assigned_by',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'creation_request',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'ended_assignee',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'open_assignee',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'relationship_establisher',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'relationship_revision',2::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'relationship_updater',1::bigint),
      ((SELECT organization_workspace_id FROM organization_0222),'target_creator',1::bigint),
      ((SELECT organization_workspace_id FROM followup_0230_org2),'access_event',1::bigint),
      ((SELECT organization_workspace_id FROM followup_0230_org2),'creation_request',1::bigint),
      ((SELECT organization_workspace_id FROM followup_0230_org2),'ended_assignee',1::bigint),
      ((SELECT organization_workspace_id FROM followup_0230_org2),'relationship_establisher',1::bigint),
      ((SELECT organization_workspace_id FROM followup_0230_org2),'relationship_revision',1::bigint),
      ((SELECT organization_workspace_id FROM followup_0230_org2),'target_creator',1::bigint)
    ) expected(workspace_id,kind,n))
  THEN RAISE EXCEPTION '0230 follow-up scope counts differ: %',actual; END IF;
END
$scope$;

ROLLBACK;
