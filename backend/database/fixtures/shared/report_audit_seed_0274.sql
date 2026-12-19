-- Synthetic only. Caller owns the transaction and the 0226 upgrade boundary.
SAVEPOINT seed_0274;
CREATE TEMP TABLE proof AS SELECT pg_temp.fixture_0164_seed('0274-'||gen_random_uuid()) AS context;
\ir report_sources_0237.sql

CREATE TEMP TABLE scope_0274 AS
SELECT (context->>'actor')::uuid AS owner_id,(context->>'workspace')::uuid AS org_id,
  (context->>'project')::uuid AS project_id,o.organization_workspace_id AS other_org_id,
  gen_random_uuid() AS other_project_id,r.app_user_id AS actor_id,gen_random_uuid() AS cycle
FROM proof CROSS JOIN LATERAL app_private.create_organization_v1(
  (context->>'actor')::uuid,gen_random_uuid(),'0274 continuing organization') o
CROSS JOIN LATERAL app_data.bootstrap_personal_context(
  'https://synthetic-0274.example.test',gen_random_uuid()::text) r;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT other_project_id,other_org_id,'0274 other project' FROM scope_0274;
SELECT app_private.configure_project_reporting_time_zone_v1(
  gen_random_uuid(),owner_id,other_project_id,0,'UTC',now()-interval '3 hours') FROM scope_0274;

-- The project-membership insert checks containment immediately.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '3 hours'
WHERE app_user_id=(SELECT owner_id FROM scope_0274)
  AND organization_workspace_id IN (SELECT org_id FROM scope_0274 UNION ALL SELECT other_org_id FROM scope_0274);
SET LOCAL session_replication_role=origin;
INSERT INTO app_data.organization_memberships
SELECT gen_random_uuid(),o,actor_id,now()-interval '3 hours',NULL
FROM scope_0274 CROSS JOIN LATERAL unnest(ARRAY[org_id,other_org_id]) o;
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,p.project_id,now()-interval '2 hours',NULL
FROM app_data.organization_memberships m JOIN scope_0274 s ON m.app_user_id=s.actor_id
JOIN app_data.projects p ON p.workspace_id=m.organization_workspace_id
WHERE p.project_id IN (s.project_id,s.other_project_id);
-- The second organization's owner needs a project membership and release grant.
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,s.other_project_id,now()-interval '2 hours',NULL
FROM app_data.organization_memberships m CROSS JOIN scope_0274 s
WHERE m.app_user_id=s.owner_id AND m.organization_workspace_id=s.other_org_id;
SET LOCAL session_replication_role=replica;
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT owner_id FROM scope_0274)
    AND organization_workspace_id IN (SELECT org_id FROM scope_0274 UNION ALL SELECT other_org_id FROM scope_0274));
SET LOCAL session_replication_role=origin;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,c.capability,now()-interval '1 hour',NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
CROSS JOIN scope_0274 s CROSS JOIN
  (VALUES ('view_anonymous_analytics'),('export_management_reports'),('view_deidentified_anomalies')) c(capability)
WHERE m.app_user_id=s.actor_id AND pm.project_id IN (s.project_id,s.other_project_id)
   OR m.app_user_id=s.owner_id AND pm.project_id=s.other_project_id;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,'release_management_reports',now()-interval '1 hour',NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
CROSS JOIN scope_0274 s WHERE m.app_user_id=s.owner_id AND pm.project_id=s.other_project_id;

INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,c.capability,now()-interval '1 hour',NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
CROSS JOIN scope_0274 s CROSS JOIN (VALUES ('export_management_reports'),('view_deidentified_anomalies')) c(capability)
WHERE m.app_user_id=s.owner_id AND pm.project_id=s.project_id;
-- Only synthetic timestamps are moved. Keep all authorization predicates intact.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_owner_assignments SET active_from_utc=now()-interval '3 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT owner_id FROM scope_0274)
    AND organization_workspace_id IN (SELECT org_id FROM scope_0274 UNION ALL SELECT other_org_id FROM scope_0274));
UPDATE app_data.management_report_capability_grants SET active_from_utc=now()-interval '1 hour'
WHERE project_membership_id IN (SELECT pm.project_membership_id FROM app_data.project_memberships pm
  JOIN app_data.organization_memberships m USING(organization_membership_id)
  WHERE m.app_user_id=(SELECT owner_id FROM scope_0274)
    AND m.organization_workspace_id IN (SELECT org_id FROM scope_0274 UNION ALL SELECT other_org_id FROM scope_0274));
UPDATE app_private.project_reporting_time_zone_versions SET
  requested_at_utc=now()-interval '3 hours',effective_from_utc=now()-interval '3 hours'
WHERE project_id IN (SELECT project_id FROM scope_0274 UNION ALL SELECT other_project_id FROM scope_0274);
UPDATE app_data.canonical_region_tree_releases SET published_at_utc=now()-interval '2 hours'
WHERE tree_version IN (SELECT tree_version FROM sources_0237);
UPDATE app_data.canonical_region_tree_current_selections SET selected_at_utc=now()-interval '2 hours',
  recorded_at_utc=now()-interval '2 hours' WHERE selected_tree_version IN (SELECT tree_version FROM sources_0237);
SET LOCAL session_replication_role=origin;

\if :{?seed_0226_report_audit}
\else
-- Publish before the read and before 0226 ends membership at transaction start.
-- Only the synthetic resolver clock changes, with its exact definition restored below.
CREATE TEMP TABLE clock_0274 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition FROM pg_proc p
WHERE p.oid IN ('app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure,
  'app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'::regprocedure);
DO $clock$ DECLARE original text:=(SELECT definition FROM clock_0274
  WHERE oid='app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure);
BEGIN
  IF position('reference_at_utc = clock_timestamp();' IN original)=0 THEN RAISE EXCEPTION '0274 resolver drift'; END IF;
  EXECUTE replace(original,'reference_at_utc = clock_timestamp();',
    'reference_at_utc = transaction_timestamp() - interval ''3 seconds'';');
END $clock$;
\endif

CREATE TEMP TABLE snapshots_0274(
  family text,project_id uuid,snapshot_id uuid,report_id text,receipt jsonb,document jsonb);
DO $publish$
DECLARE r record; receipt jsonb; document jsonb; snapshot uuid; request uuid;
BEGIN
  FOR r IN SELECT f.family,s.project_id,s.owner_id FROM pg_temp.fixture_0164_families() f CROSS JOIN scope_0274 s
    UNION ALL SELECT 'channel',project_id,owner_id FROM scope_0274
    UNION ALL SELECT 'channel',other_project_id,owner_id FROM scope_0274
  LOOP
    request:=gen_random_uuid();
    IF r.family='channel' THEN
      SELECT app_private.release_management_report_snapshot_v2(request,r.owner_id,r.project_id,'contact_sessions_by_channel_two_periods',1) INTO receipt;
    ELSE
      EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',(
        SELECT releaser FROM pg_temp.fixture_0164_families() WHERE family=r.family))
        INTO STRICT receipt USING request,r.owner_id,r.project_id,(
          SELECT report_id FROM pg_temp.fixture_0164_families() WHERE family=r.family);
    END IF;
    IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline' THEN
      RAISE EXCEPTION '0274 % release failed: %',r.family,receipt;
    END IF;
    snapshot:=(receipt->>'released_snapshot_id')::uuid;
    SELECT protected_report INTO STRICT document FROM app_private.management_report_snapshots WHERE snapshot_id=snapshot;
    INSERT INTO snapshots_0274 VALUES(r.family,r.project_id,snapshot,document->>'report_id',receipt,document);
  END LOOP;
END
$publish$;

\if :{?seed_0226_report_audit}
\else
DO $read_clock$ BEGIN
  EXECUTE replace((SELECT definition FROM clock_0274
    WHERE oid='app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure),
    'reference_at_utc = clock_timestamp();',
    'reference_at_utc = transaction_timestamp() - interval ''1 second'';');
  IF position(E'reference_at_utc := COALESCE(\n    requested_reference_at_utc,\n    clock_timestamp()\n  );'
    IN (SELECT definition FROM clock_0274
    WHERE oid='app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'::regprocedure))=0
  THEN RAISE EXCEPTION '0274 recovery resolver drift'; END IF;
  EXECUTE replace((SELECT definition FROM clock_0274
    WHERE oid='app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'::regprocedure),
    E'reference_at_utc := COALESCE(\n    requested_reference_at_utc,\n    clock_timestamp()\n  );',
    'reference_at_utc := COALESCE(requested_reference_at_utc, transaction_timestamp() - interval ''1 second'');');
END $read_clock$;
\endif

-- Every successful read must reference an already released report.
DO $cutoffs$ BEGIN
  IF (SELECT count(*) FROM snapshots_0274)<>6 OR EXISTS (
    SELECT FROM snapshots_0274 x JOIN app_private.management_report_snapshots s USING(snapshot_id)
    CROSS JOIN scope_0274 scope
    WHERE s.project_id<>x.project_id OR s.data_cutoff_utc >
      (app_private.resolve_management_report_authorization_v1(scope.owner_id,x.project_id,
        'view_anonymous_analytics')->>'reference_at_utc')::timestamptz
  ) THEN RAISE EXCEPTION '0274 invalid snapshot cutoff or project'; END IF;
END $cutoffs$;

DO $reads$
DECLARE r record; f record; result jsonb;
BEGIN
  FOR r IN SELECT x.*,a.actor FROM snapshots_0274 x CROSS JOIN scope_0274 s
    CROSS JOIN LATERAL unnest(ARRAY[s.owner_id,s.actor_id]) a(actor)
  LOOP
    SELECT CASE r.family
      WHEN 'channel' THEN 'list_authorized_management_report_snapshots_v1'
      WHEN 'interest' THEN 'list_authorized_management_interest_report_snapshots_v1'
      WHEN 'current_city' THEN 'list_authorized_management_current_city_report_snapshots_v1'
      WHEN 'original_region' THEN 'list_authorized_management_original_region_report_snapshots_v1'
      WHEN 'consent' THEN 'list_authorized_management_follow_up_consent_snapshots_v1' END AS directory INTO f;
    EXECUTE format('SELECT app_private.%I($1,$2,$3)',CASE WHEN r.family='channel'
      THEN 'read_authorized_management_report_snapshot_v1'
      ELSE (SELECT reader FROM pg_temp.fixture_0164_families() WHERE family=r.family) END)
      INTO STRICT result USING r.actor,r.project_id,r.snapshot_id;
    IF result->>'result_status' IS DISTINCT FROM 'completed'
      OR result->'protected_report' IS DISTINCT FROM r.document THEN
      RAISE EXCEPTION '0274 % detail failed: %',r.family,result;
    END IF;
    EXECUTE format('SELECT app_private.%I($1,$2)',f.directory)
      INTO STRICT result USING r.actor,r.project_id;
    IF NOT EXISTS(SELECT FROM jsonb_array_elements(result->'snapshots') x
      WHERE x->>'snapshot_id'=r.snapshot_id::text) THEN
      RAISE EXCEPTION '0274 % directory missing snapshot: %',r.family,result;
    END IF;
    IF r.family='channel' THEN
      SELECT app_private.export_authorized_management_report_snapshot_v1(r.actor,r.project_id,r.snapshot_id) INTO result;
      IF result->>'result_status' IS DISTINCT FROM 'completed'
        OR result#>'{export_document,report}' IS DISTINCT FROM r.document THEN
        RAISE EXCEPTION '0274 channel export failed: %',result;
      END IF;
    END IF;
  END LOOP;
  FOR r IN SELECT s.actor_id,s.project_id,x.snapshot_id FROM scope_0274 s
    JOIN snapshots_0274 x ON x.project_id=s.other_project_id AND x.family='channel'
  LOOP
    SELECT app_private.read_authorized_management_report_snapshot_v1(r.actor_id,r.project_id,r.snapshot_id) INTO result;
    IF result->>'result_status' IS DISTINCT FROM 'not_found'
      OR result->>'requested_snapshot_id' IS DISTINCT FROM r.snapshot_id::text
      OR result->>'resolved_snapshot_id' IS NOT NULL THEN RAISE EXCEPTION '0274 cross-org detail: %',result; END IF;
    SELECT app_private.export_authorized_management_report_snapshot_v1(r.actor_id,r.project_id,r.snapshot_id) INTO result;
    IF result->>'result_status' IS DISTINCT FROM 'not_found'
      OR result->>'requested_snapshot_id' IS DISTINCT FROM r.snapshot_id::text
      OR result->>'resolved_snapshot_id' IS NOT NULL THEN RAISE EXCEPTION '0274 cross-org export: %',result; END IF;
  END LOOP;
  FOR r IN SELECT p.project_id,a.actor FROM scope_0274 s
    CROSS JOIN LATERAL unnest(ARRAY[s.project_id,s.other_project_id]) p(project_id)
    CROSS JOIN LATERAL unnest(ARRAY[s.owner_id,s.actor_id]) a(actor)
  LOOP
    SELECT app_private.list_authorized_deidentified_location_anomalies_v1(r.actor,r.project_id) INTO result;
    IF result->>'project_id' IS DISTINCT FROM r.project_id::text
      OR jsonb_typeof(result->'anomalies') IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION '0274 anomaly directory failed: %',result;
    END IF;
  END LOOP;
END
$reads$;
\if :{?seed_0226_report_audit}
\else
DO $restore$ DECLARE original text; BEGIN FOR original IN SELECT definition FROM clock_0274 LOOP EXECUTE original; END LOOP; END $restore$;
\endif
SET CONSTRAINTS ALL IMMEDIATE;
RELEASE SAVEPOINT seed_0274;
