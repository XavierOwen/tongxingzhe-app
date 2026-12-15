\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?check_0227_scope}
CREATE TEMP TABLE actor_0221 AS
SELECT app_user_id,cycle,subject FROM public.fixture_0227_scope;
CREATE TEMP TABLE organization_0222 AS
SELECT organization_workspace_id FROM public.fixture_0227_scope;
CREATE TEMP TABLE author_scope_0229_second_org AS
SELECT second_organization_workspace_id AS organization_workspace_id
FROM public.fixture_0227_scope;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0229_due_organization_author_scope'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT saved FROM public.fixture_0227_scope)
  THEN RAISE EXCEPTION '0229 changed 0227 stored facts'; END IF;
END
$upgrade$;
\else
\if :{?seed_0227_scope}
\set subject_0229 'upgrade-0229-author-scope'
\else
\set subject_0229 'fresh-0229-author-scope'
\endif
\set subject_0222 :subject_0229
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0229_organization_author_scope.sql

DO $request$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$request$;

\if :{?seed_0227_scope}
DO $seed$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
  THEN RAISE EXCEPTION '0229 upgrade seed requires 0227 baseline'; END IF;
END
$seed$;
CREATE TABLE public.fixture_0227_scope AS
SELECT a.*, (SELECT organization_workspace_id FROM organization_0222) AS organization_workspace_id,
       (SELECT organization_workspace_id FROM author_scope_0229_second_org) AS second_organization_workspace_id,
       pg_temp.fixture_database_state() AS saved FROM actor_0221 a;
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
      'app_private.due_organization_author_scope_v1(uuid,uuid)'::regprocedure,'EXECUTE')
    OR (SELECT proconfig FROM pg_proc WHERE oid='app_private.due_organization_author_scope_v1(uuid,uuid)'::regprocedure)
      IS DISTINCT FROM ARRAY['search_path=pg_catalog']
  THEN RAISE EXCEPTION '0229 scope function ACL or search_path'; END IF;

  BEGIN
    PERFORM * FROM app_private.due_organization_author_scope_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0229 accepted before expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'account expiry not due' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM * FROM app_private.due_organization_author_scope_v1(a.app_user_id,gen_random_uuid());
    RAISE EXCEPTION '0229 accepted old cycle';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0229 rejected scope query changed facts'; END IF;

  -- The private query intentionally reports organizations only. Backdate this
  -- synthetic cycle after the pre-due rejection, preserving its exact 720-hour span.
  SET CONSTRAINTS ALL DEFERRED;
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE app_user_id=a.app_user_id;
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE request_id=a.cycle;
  SET LOCAL session_replication_role=origin;
  SELECT jsonb_agg(jsonb_build_object('organization_workspace_id',organization_workspace_id,
      'authored_contacts',authored_contacts,'edited_revisions',edited_revisions)
      ORDER BY organization_workspace_id)
    INTO actual FROM app_private.due_organization_author_scope_v1(a.app_user_id,a.cycle);
  SELECT jsonb_agg(jsonb_build_object('organization_workspace_id',organization_workspace_id,
      'authored_contacts',authored_contacts,'edited_revisions',edited_revisions)
      ORDER BY organization_workspace_id)
    INTO replay FROM app_private.due_organization_author_scope_v1(a.app_user_id,a.cycle);
  IF actual IS DISTINCT FROM replay
    OR actual IS DISTINCT FROM (
      SELECT jsonb_agg(jsonb_build_object('organization_workspace_id',workspace_id,
        'authored_contacts',authored,'edited_revisions',edited) ORDER BY workspace_id)
      FROM (VALUES
        ((SELECT organization_workspace_id FROM organization_0222),1::bigint,3::bigint),
        ((SELECT organization_workspace_id FROM author_scope_0229_second_org),0::bigint,1::bigint)
      ) expected(workspace_id,authored,edited))
  THEN RAISE EXCEPTION '0229 organization author scope counts differ: %',actual; END IF;
END
$scope$;

ROLLBACK;
