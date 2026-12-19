-- Disposable synthetic PostgreSQL history. The optional 0030 seed commits
-- only test data for the real migration runner; every current exercise rolls back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?prepare_0084_pretrusted_report}
-- The real 0085 preflight refuses organization data without an owner.
-- This additional synthetic setup occurs after the schema first has an
-- owner table. It does not add owners or permissions to the old report.
DO $owner_baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0084_organization_creation'
  THEN RAISE EXCEPTION '0282 requires the actual 0084 owner table'; END IF;
END
$owner_baseline$;
INSERT INTO app_data.organization_owner_assignments(organization_owner_assignment_id,organization_membership_id,active_from_utc)
SELECT gen_random_uuid(),owner_membership_id,transaction_timestamp() FROM public.fixture_0282_scope
UNION ALL SELECT gen_random_uuid(),other_owner_membership_id,transaction_timestamp() FROM public.fixture_0282_scope;
COMMIT;
\quit
\endif

\if :{?check_0030_pretrusted_report}
CREATE TEMP TABLE scope_0282 AS TABLE public.fixture_0282_scope;
CREATE TEMP TABLE legacy_0282 AS TABLE public.fixture_0282_legacy;
DO $upgraded$
BEGIN
  IF NOT EXISTS (SELECT FROM app_migrations.schema_migrations WHERE version='0031_trusted_management_report_release')
    OR NOT EXISTS (SELECT FROM app_migrations.schema_migrations WHERE version='0227_coordinate_account_expiry')
  THEN RAISE EXCEPTION '0282 requires actual trusted release and account expiry migrations'; END IF;
END
$upgraded$;
\else
\ir shared/pretrusted_report_seed_0282.sql
\if :{?seed_0030_pretrusted_report}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0030_management_report_authorization'
  THEN RAISE EXCEPTION '0282 requires the real 0030 historical schema'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0282_scope AS TABLE scope_0282;
CREATE TABLE public.fixture_0282_legacy AS TABLE legacy_0282;
COMMIT;
\quit
\endif
\endif

\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),p.project_membership_id,'export_management_reports',now()-interval '1 minute',NULL
FROM app_data.project_memberships p JOIN app_data.organization_memberships m USING(organization_membership_id)
JOIN scope_0282 s ON m.app_user_id=s.owner_id AND p.project_id IN (s.member_project_id,s.foreign_project_id,s.trusted_project_id);
SET CONSTRAINTS ALL IMMEDIATE;

CREATE FUNCTION pg_temp.require_legacy_0282() RETURNS void LANGUAGE plpgsql AS $history$
BEGIN
  IF (SELECT count(*) FROM legacy_0282)<>7 OR (SELECT count(*) FROM legacy_0282 WHERE snapshot_id IS NOT NULL)<>5
    OR EXISTS (SELECT FROM legacy_0282 l
      LEFT JOIN app_private.management_report_release_attempts a ON a.release_request_id=l.request_id
      LEFT JOIN app_private.management_report_snapshots s ON s.snapshot_id=l.snapshot_id
      LEFT JOIN app_private.management_report_release_request_claims c ON c.release_request_id=l.request_id
      WHERE to_jsonb(a) IS DISTINCT FROM l.attempt_document OR to_jsonb(s) IS DISTINCT FROM l.document
        OR c.release_family_id IS DISTINCT FROM 'channel_management_report_snapshot_release'
        OR EXISTS (SELECT FROM app_private.management_report_release_v2_attempts v
          WHERE v.release_request_id=l.request_id OR v.delegated_release_request_id=l.request_id OR v.released_snapshot_id=l.snapshot_id))
  THEN RAISE EXCEPTION '0282 old private release or claim evidence differs'; END IF;
END
$history$;
SELECT pg_temp.require_legacy_0282();

-- Membership and capability can agree with the caller-supplied v1 time.
-- The old private contract still supplied no trusted authorization evidence.
DO $old_sources$
DECLARE l record; s record; matching_interval boolean;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  FOR l IN SELECT * FROM legacy_0282 WHERE actor_id=s.actor_id LOOP
    SELECT EXISTS (SELECT FROM app_data.projects p
      JOIN app_data.project_memberships pm USING(project_id)
      JOIN app_data.organization_memberships m USING(organization_membership_id)
      JOIN app_data.management_report_capability_grants g USING(project_membership_id)
      WHERE p.project_id=l.project_id AND p.workspace_id=m.organization_workspace_id
        AND m.app_user_id=l.actor_id AND g.capability_id='release_management_reports'
        AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> (l.attempt_document->>'requested_at_utc')::timestamptz
        AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> (l.attempt_document->>'requested_at_utc')::timestamptz
        AND tstzrange(g.active_from_utc,g.inactive_from_utc,'[)') @> (l.attempt_document->>'requested_at_utc')::timestamptz)
      INTO matching_interval;
    IF matching_interval IS DISTINCT FROM (l.project_id=s.member_project_id)
    THEN RAISE EXCEPTION '0282 historical membership contrast missing'; END IF;
  END LOOP;
  IF has_function_privilege('tongxingzhe_runtime',
    'app_private.release_management_report_snapshot_v1(uuid,uuid,uuid,text,integer,text,timestamptz,timestamptz)','EXECUTE')
    OR has_function_privilege('tongxingzhe_runtime','app_private.read_management_report_snapshot_v1(uuid)','EXECUTE')
  THEN RAISE EXCEPTION '0282 historical private entry is available to runtime'; END IF;
END
$old_sources$;

DO $access$
DECLARE s record; l record; p uuid; request uuid; old_snapshot uuid; new_snapshot uuid; result jsonb; saved jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  SELECT snapshot_id INTO STRICT old_snapshot FROM legacy_0282 WHERE project_id=s.foreign_project_id
    AND receipt->>'result_status'='approved_baseline';
  saved:=pg_temp.fixture_database_state();
  BEGIN
    PERFORM app_private.read_authorized_management_report_snapshot_v1(s.actor_id,s.foreign_project_id,old_snapshot);
    RAISE EXCEPTION '0282 read allowed a foreign actor';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_private.export_authorized_management_report_snapshot_v1(s.actor_id,s.foreign_project_id,old_snapshot);
    RAISE EXCEPTION '0282 export allowed a foreign actor';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_private.list_authorized_management_report_snapshots_v1(s.actor_id,s.foreign_project_id);
    RAISE EXCEPTION '0282 directory allowed a foreign actor';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_private.release_management_report_snapshot_v2(gen_random_uuid(),s.actor_id,s.foreign_project_id,'contact_sessions_by_channel_two_periods',1);
    RAISE EXCEPTION '0282 trusted release allowed a foreign actor';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  FOR l IN TABLE legacy_0282 LOOP
    result:=app_private.release_management_report_snapshot_v1(l.request_id,l.actor_id,l.project_id,
      'contact_sessions_by_channel_two_periods',1,'UTC',(l.attempt_document->>'data_cutoff_utc')::timestamptz,
      (l.attempt_document->>'requested_at_utc')::timestamptz);
    IF result IS DISTINCT FROM l.receipt THEN RAISE EXCEPTION '0282 original private replay differs'; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0282 denied authorization or original private replay changed rows'; END IF;

  FOR l IN SELECT * FROM legacy_0282 WHERE snapshot_id IS NOT NULL LOOP
    IF app_private.read_management_report_snapshot_v1(l.snapshot_id) IS DISTINCT FROM l.document->'protected_report'
    THEN RAISE EXCEPTION '0282 stored legacy report changed'; END IF;
    result:=app_private.read_authorized_management_report_snapshot_v1(s.owner_id,l.project_id,l.snapshot_id);
    IF result->>'result_status' IS DISTINCT FROM 'untrusted_provenance' OR result->>'protected_report' IS NOT NULL
    THEN RAISE EXCEPTION '0282 old report obtained trusted read'; END IF;
    result:=app_private.export_authorized_management_report_snapshot_v1(s.owner_id,l.project_id,l.snapshot_id);
    IF result->>'result_status' IS DISTINCT FROM 'untrusted_provenance' OR result->>'export_document' IS NOT NULL
    THEN RAISE EXCEPTION '0282 old report obtained trusted export'; END IF;
    result:=app_private.read_management_report_snapshot_lifecycle_v1(l.project_id,l.snapshot_id);
    IF result->>'lifecycle_status' IS DISTINCT FROM 'not_found'
    THEN RAISE EXCEPTION '0282 lifecycle trusted an old report'; END IF;
  END LOOP;
  FOREACH p IN ARRAY ARRAY[s.member_project_id,s.foreign_project_id] LOOP
    result:=app_private.list_authorized_management_report_snapshots_v1(s.owner_id,p);
    IF result->'snapshots' IS DISTINCT FROM '[]'::jsonb
    THEN RAISE EXCEPTION '0282 directory returned old reports'; END IF;
    SELECT snapshot_id INTO STRICT old_snapshot FROM legacy_0282 WHERE project_id=p AND receipt->>'result_status'='approved_baseline';
    SELECT snapshot_id INTO STRICT new_snapshot FROM legacy_0282 WHERE project_id=p AND actor_id=s.owner_id AND snapshot_id IS NOT NULL;
    saved:=pg_temp.fixture_database_state();
    BEGIN
      PERFORM app_private.declare_management_report_snapshot_replacement_v1(gen_random_uuid(),s.owner_id,p,
        old_snapshot,new_snapshot,'contact_revision');
      RAISE EXCEPTION '0282 old report received a trusted replacement';
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM<>'management report replacement provenance is untrusted' THEN RAISE; END IF;
    END;
    BEGIN
      PERFORM app_private.release_management_report_snapshot_v2(
        (SELECT request_id FROM legacy_0282 WHERE snapshot_id=new_snapshot),s.owner_id,p,'contact_sessions_by_channel_two_periods',1);
      RAISE EXCEPTION '0282 old request acquired v2 provenance';
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM<>'trusted release request id was already used by v1' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0282 failed historical requests changed state'; END IF;

    request:=gen_random_uuid();
    result:=app_private.release_management_report_snapshot_v2(request,s.owner_id,p,'contact_sessions_by_channel_two_periods',1);
    IF result->>'result_status' IS DISTINCT FROM 'blocked'
      OR result->'reason_codes' IS DISTINCT FROM '["release_lineage_missing_v2_provenance"]'::jsonb
      OR EXISTS (SELECT FROM app_private.management_report_release_attempts WHERE release_request_id=request)
    THEN RAISE EXCEPTION '0282 trusted successor over untrusted lineage did not stop: %',result; END IF;
    saved:=pg_temp.fixture_database_state();
    IF app_private.release_management_report_snapshot_v2(request,s.owner_id,p,'contact_sessions_by_channel_two_periods',1) IS DISTINCT FROM result
      OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0282 blocked successor replay changed state'; END IF;
  END LOOP;

  -- A clean project in the same organization still permits a trusted v1
  -- publication, read and exact retry through the trusted-v2 contract.
  request:=gen_random_uuid();
  result:=app_private.release_management_report_snapshot_v2(request,s.owner_id,s.trusted_project_id,'contact_sessions_by_channel_two_periods',1);
  IF result->>'result_status' IS DISTINCT FROM 'approved_baseline' OR result->>'released_snapshot_id' IS NULL
  THEN RAISE EXCEPTION '0282 clean project trusted baseline failed'; END IF;
  new_snapshot:=(result->>'released_snapshot_id')::uuid;
  saved:=pg_temp.fixture_database_state();
  IF app_private.release_management_report_snapshot_v2(request,s.owner_id,s.trusted_project_id,'contact_sessions_by_channel_two_periods',1) IS DISTINCT FROM result
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0282 clean project trusted replay failed'; END IF;
  IF app_private.read_authorized_management_report_snapshot_v1(s.owner_id,s.trusted_project_id,new_snapshot)->'protected_report'
      IS DISTINCT FROM (SELECT protected_report FROM app_private.management_report_snapshots WHERE snapshot_id=new_snapshot)
  THEN RAISE EXCEPTION '0282 clean project trusted read failed'; END IF;
END
$access$;
SELECT pg_temp.require_legacy_0282();

SELECT app_private.request_account_deletion_v1(actor_id,cycle) FROM scope_0282;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0282);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0282);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(actor_id,cycle) FROM scope_0282;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT pg_temp.require_legacy_0282();

DO $expiry$
DECLARE s record; saved jsonb:=pg_temp.fixture_database_state(); references_left jsonb; p uuid; request uuid; result jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  SELECT jsonb_object_agg(table_name,reference_count) INTO references_left FROM pg_temp.direct_account_fk_counts_0254(s.actor_id);
  IF references_left IS DISTINCT FROM '{"external_identities":1,"organization_memberships":1,"management_report_release_attempts":5,"management_report_snapshots":3}'::jsonb
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=s.actor_id)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_membership_id=s.member_id AND app_user_id=s.actor_id AND inactive_from_utc<=now())
  THEN RAISE EXCEPTION '0282 unexpected references after actual account expiry: %',references_left; END IF;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle);
  BEGIN
    DELETE FROM app_data.external_identities WHERE app_user_id=s.actor_id;
    DELETE FROM app_data.app_users WHERE app_user_id=s.actor_id;
    RAISE EXCEPTION '0282 legacy references did not block retirement';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  BEGIN
    PERFORM app_private.release_management_report_snapshot_v2(gen_random_uuid(),s.actor_id,s.member_project_id,'contact_sessions_by_channel_two_periods',1);
    RAISE EXCEPTION '0282 expired member obtained trusted publication';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0282 retirement rejection or expiry replay changed state'; END IF;

  -- Calendar v2 uses a separate lineage. It neither reads nor promotes the
  -- legacy snapshot and can publish under B's current real authorization.
  FOREACH p IN ARRAY ARRAY[s.member_project_id,s.foreign_project_id] LOOP
    request:=gen_random_uuid();
    result:=app_private.release_management_channel_week_v2(request,s.owner_id,p);
    IF result->>'result_status' IS DISTINCT FROM 'approved_baseline'
      OR result->>'compared_snapshot_id' IS NOT NULL OR result->>'released_snapshot_id' IS NULL
    THEN RAISE EXCEPTION '0282 independent calendar-v2 baseline failed: %',result; END IF;
    saved:=pg_temp.fixture_database_state();
    IF app_private.release_management_channel_week_v2(request,s.owner_id,p) IS DISTINCT FROM result
      OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0282 calendar-v2 replay changed history'; END IF;
  END LOOP;
END
$expiry$;
SELECT pg_temp.require_legacy_0282();

\ir shared/pretrusted_report_purge_0282.sql
ROLLBACK;
