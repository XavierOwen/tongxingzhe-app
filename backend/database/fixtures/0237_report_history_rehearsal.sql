-- Only for a disposable PostgreSQL 16 synthetic database. Run from repository root.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

\if :{?check_0226_publisher_history}
CREATE TEMP TABLE proof AS TABLE public.fixture_0226_publisher_proof;
CREATE TEMP TABLE control AS TABLE public.fixture_0226_publisher_control;
CREATE TEMP TABLE sources_0237 AS TABLE public.fixture_0226_publisher_sources;
CREATE TEMP TABLE families_0237 AS TABLE public.fixture_0226_publisher_families;
CREATE TEMP TABLE original_release AS TABLE public.fixture_0226_publisher_original;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
  THEN RAISE EXCEPTION '0264 requires an upgraded 0227 database'; END IF;
END
$upgrade$;
\else

CREATE TEMP TABLE proof AS
SELECT pg_temp.fixture_0164_seed('0237-' || gen_random_uuid()) AS context,
  gen_random_uuid() AS cycle;
CREATE TEMP TABLE control AS
SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0237.example.test',gen_random_uuid()::text);
INSERT INTO app_data.organization_memberships
  (organization_membership_id,organization_workspace_id,app_user_id,active_from_utc)
SELECT gen_random_uuid(),(context->>'workspace')::uuid,app_user_id,transaction_timestamp() FROM proof CROSS JOIN control;
INSERT INTO app_data.organization_owner_assignments
  (organization_owner_assignment_id,organization_membership_id,active_from_utc)
SELECT gen_random_uuid(),m.organization_membership_id,transaction_timestamp()
FROM app_data.organization_memberships m CROSS JOIN control CROSS JOIN proof
WHERE m.app_user_id=control.app_user_id AND m.organization_workspace_id=(context->>'workspace')::uuid;

-- Nonempty original-region input from the same released canonical tree.
-- Both completed periods have a resolved source and an unchanged feed record.
CREATE TEMP TABLE sources_0237 AS
SELECT '0237-'||period.key||'-'||(p.context->>'project') AS contact_id,
  (p.context->>'actor')::uuid AS actor,q.project_id,q.questionnaire_version_id,
  (p.context->>'workspace')::uuid AS workspace_id,t.tree_version,
  (period.bounds->>'start_utc')::timestamptz AS occurred_at
FROM proof p JOIN app_data.questionnaire_versions q ON q.project_id=(p.context->>'project')::uuid
CROSS JOIN app_data.canonical_region_tree_releases t
CROSS JOIN LATERAL jsonb_each(app_private.resolve_management_report_periods_v1(p.context->>'zone',clock_timestamp()))
  AS period(key,bounds)
WHERE t.is_current AND period.key IN ('previous_period','current_period');
INSERT INTO app_data.contacts(contact_id,app_user_id,workspace_id,project_id,questionnaire_version_id,
  occurred_at_utc,occurred_time_zone,first_submitted_at_utc,channel,location_kind,place_name,
  smallest_region_id,region_tree_version,reach_count,interest_level)
SELECT contact_id,actor,workspace_id,project_id,questionnaire_version_id,occurred_at,
  'UTC',occurred_at,'face_to_face','resolved','0237 venue',tree_version||'-venue',tree_version,1,2
FROM sources_0237;
INSERT INTO app_data.contact_revisions(contact_id,revision_number,revision_kind,revised_by_app_user_id,snapshot)
SELECT contact_id,1,'submitted',actor,jsonb_build_object('contactId',contact_id,
  'location',jsonb_build_object('kind','resolved','placeName','0237 venue',
    'smallestRegionId',tree_version||'-venue','regionTreeVersion',tree_version))
FROM sources_0237;
INSERT INTO app_data.change_feed(app_user_id,workspace_id,project_id,aggregate_id,revision_number,change_type)
SELECT actor,workspace_id,project_id,contact_id,1,'contact.submitted' FROM sources_0237;

CREATE TEMP TABLE families_0237 AS
SELECT family,gen_random_uuid() AS release_id
FROM (VALUES ('channel'),('interest'),('current_city'),('original_region'),('consent')) families(family);
CREATE TEMP TABLE original_release(family text PRIMARY KEY,document jsonb,receipt jsonb);
DO $publish$
DECLARE p record; f record; released jsonb; stored jsonb;
BEGIN
  SELECT * INTO STRICT p FROM proof;
  FOR f IN TABLE families_0237 LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||f.family||'_week_v2')
      INTO STRICT released USING f.release_id,(p.context->>'actor')::uuid,(p.context->>'project')::uuid;
    IF released->>'result_status' IS DISTINCT FROM 'approved_baseline' THEN
      RAISE EXCEPTION '0237 % expected approved baseline, got %',f.family,released;
    END IF;
    EXECUTE format('SELECT to_jsonb(r) FROM app_private.%I r WHERE release_request_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO STRICT stored USING f.release_id;
    INSERT INTO original_release VALUES(f.family,stored,released);
  END LOOP;
END
$publish$;

\if :{?seed_0226_publisher_history}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0264 requires a populated 0226 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0226_publisher_proof AS TABLE proof;
CREATE TABLE public.fixture_0226_publisher_control AS TABLE control;
CREATE TABLE public.fixture_0226_publisher_sources AS TABLE sources_0237;
CREATE TABLE public.fixture_0226_publisher_families AS TABLE families_0237;
CREATE TABLE public.fixture_0226_publisher_original AS TABLE original_release;
COMMIT;
\quit
\endif
\endif

\ir shared/report_recovery_replay_0255.sql

-- Start a separate cycle after restoration for the original expiry proof.
SELECT app_private.request_account_deletion_v1((context->>'actor')::uuid,cycle) FROM proof;
-- Backdate only this synthetic cycle and its membership periods.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM proof);
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '2 hours'
WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof);
UPDATE app_data.organization_owner_assignments SET active_from_utc=now()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof));
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof));
UPDATE app_data.management_report_capability_grants SET active_from_utc=now()-interval '2 hours'
WHERE project_membership_id IN (SELECT project_membership_id FROM app_data.project_memberships
  JOIN app_data.organization_memberships USING(organization_membership_id)
  WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof));
SET LOCAL session_replication_role=origin;
SELECT app_private.end_due_account_memberships_v1((context->>'actor')::uuid,cycle) FROM proof;
SET CONSTRAINTS ALL IMMEDIATE;

DO $proof$
DECLARE p record; f record; actor uuid; project uuid; actual jsonb; n bigint; request_id uuid;
BEGIN
  SELECT * INTO STRICT p FROM proof;
  actor := (p.context->>'actor')::uuid;
  project := (p.context->>'project')::uuid;
  IF (SELECT count(*) FROM original_release)<>5 OR (SELECT count(*) FROM sources_0237)<>2
  THEN RAISE EXCEPTION '0237 missing report controls'; END IF;
  IF (SELECT count(*) FROM pg_temp.direct_account_fk_counts_0254(actor) scope
    JOIN families_0237 family_row ON scope.table_name::text='management_'||family_row.family||'_week_v2_releases'
    WHERE scope.schema_name='app_private' AND scope.column_name='requested_by_app_user_id'
      AND scope.reference_count=1)<>5
  THEN RAISE EXCEPTION '0254 published receipt references were not retained'; END IF;
  FOR f IN SELECT * FROM families_0237 JOIN original_release USING(family) LOOP
    EXECUTE format('SELECT to_jsonb(r) FROM app_private.%I r
      JOIN app_data.organization_memberships m USING(organization_membership_id)
      JOIN app_data.project_memberships pm ON pm.project_membership_id=r.project_membership_id
        AND pm.organization_membership_id=m.organization_membership_id
      JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=r.capability_grant_id
        AND g.project_membership_id=pm.project_membership_id
      WHERE r.release_request_id=$1 AND r.requested_by_app_user_id=$2 AND m.app_user_id=$2
        AND r.result_status=''approved_baseline'' AND r.snapshot_id IS NOT NULL
        AND r.result_document=$3 AND r.protected_report IS NOT NULL
        AND pm.project_id=r.project_id AND m.organization_workspace_id=r.organization_workspace_id
        AND g.capability_id=''release_management_reports'' AND m.inactive_from_utc=transaction_timestamp()
        AND pm.inactive_from_utc=transaction_timestamp() AND g.inactive_from_utc=transaction_timestamp()',
      'management_'||f.family||'_week_v2_releases') INTO STRICT actual USING f.release_id,actor,f.receipt;

    FOREACH request_id IN ARRAY ARRAY[f.release_id,gen_random_uuid()] LOOP
      BEGIN
        EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||f.family||'_week_v2')
          USING request_id,actor,project;
        RAISE EXCEPTION '0237 % authorized a release request after expiry',f.family;
      EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF;
      END;
    END LOOP;

    BEGIN
      EXECUTE format('UPDATE app_private.%I SET requested_by_app_user_id=$1 WHERE release_request_id=$2',
        'management_'||f.family||'_week_v2_releases') USING (SELECT app_user_id FROM control),f.release_id;
      RAISE EXCEPTION '0237 % allowed a release actor change',f.family;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'management report release history is immutable' THEN RAISE; END IF;
    END;
    EXECUTE format('SELECT count(*) FROM app_private.%I WHERE project_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO n USING project;
    IF n<>1 OR actual IS DISTINCT FROM f.document THEN RAISE EXCEPTION '0237 % release history changed',f.family; END IF;
  END LOOP;
END
$proof$;
\ir shared/report_successor_release_0264.sql
\ir shared/report_history_organization_purge_0265.sql
ROLLBACK;
