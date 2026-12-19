-- Synthetic only. Caller owns the transaction and the 0226 upgrade boundary.
-- Requires the committed or in-transaction 0275 seed and its temporary tables.
SAVEPOINT seed_0276;

\if :{?seed_0226_joint_report_roles}
SET LOCAL fixture_0276.synthetic = 'off';
\else
SET LOCAL fixture_0276.synthetic = 'on';
-- Preserve the authorization and opt-in definitions. The synthetic clock is after all
-- legacy cutoffs and before the transaction's membership expiry.
CREATE TEMP TABLE clock_0276 AS SELECT p.oid,pg_get_functiondef(p.oid) AS definition
FROM pg_proc p WHERE p.oid IN (
  'app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure,
  'app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'::regprocedure,
  'app_private.configure_management_follow_up_consent_opt_in_v1(uuid,uuid,text,uuid,integer,boolean)'::regprocedure);
DO $clock$
DECLARE strict_definition text; recovery_definition text; opt_in_definition text;
BEGIN
  SELECT definition INTO STRICT strict_definition FROM clock_0276
  WHERE oid='app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure;
  SELECT definition INTO STRICT recovery_definition FROM clock_0276
  WHERE oid='app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'::regprocedure;
  SELECT definition INTO STRICT opt_in_definition FROM clock_0276
  WHERE oid='app_private.configure_management_follow_up_consent_opt_in_v1(uuid,uuid,text,uuid,integer,boolean)'::regprocedure;
  IF position('reference_at_utc = clock_timestamp();' IN strict_definition)=0
    OR position(E'authorization_reference_at_utc :=\n    pg_catalog.clock_timestamp();' IN opt_in_definition)=0
    OR position(E'reference_at_utc := COALESCE(\n    requested_reference_at_utc,\n    clock_timestamp()\n  );' IN recovery_definition)=0
    OR EXISTS (SELECT FROM releases_0275 r JOIN app_private.management_report_snapshots s USING(snapshot_id)
      WHERE s.data_cutoff_utc >= transaction_timestamp()-interval '1 second')
  THEN RAISE EXCEPTION '0276 synthetic clock precondition failed'; END IF;
  EXECUTE replace(strict_definition,'reference_at_utc = clock_timestamp();',
    'reference_at_utc = transaction_timestamp() - interval ''1 second'';');
  EXECUTE replace(recovery_definition,
    E'reference_at_utc := COALESCE(\n    requested_reference_at_utc,\n    clock_timestamp()\n  );',
    'reference_at_utc := COALESCE(requested_reference_at_utc, transaction_timestamp() - interval ''1 second'');');
  -- 0154 records microseconds with a second clock read in the opt-in writer.
  EXECUTE replace(opt_in_definition,E'authorization_reference_at_utc :=\n    pg_catalog.clock_timestamp();',
    'authorization_reference_at_utc := transaction_timestamp() - interval ''1 second'';');
END $clock$;
\endif

CREATE TEMP TABLE week_requests_0276(
  family text,project_id uuid,request_id uuid,receipt jsonb);
DO $publish$
DECLARE r record; request uuid; receipt jsonb;
BEGIN
  FOR r IN SELECT f.family,s.project_id,s.actor_id FROM families_0275 f CROSS JOIN scope_0275 s
    UNION ALL SELECT 'channel',other_project_id,actor_id FROM scope_0275
  LOOP
    request:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||r.family||'_week_v2')
      INTO STRICT receipt USING request,r.actor_id,r.project_id;
    IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
      OR receipt->>'released_snapshot_id' IS NULL
    THEN RAISE EXCEPTION '0276 % week baseline failed: %',r.family,receipt; END IF;
    INSERT INTO week_requests_0276 VALUES(r.family,r.project_id,request,receipt);
  END LOOP;
END $publish$;

DO $reads$
DECLARE r record; directory text; reader text; result jsonb;
BEGIN
  FOR r IN SELECT x.*,s.actor_id FROM releases_0275 x CROSS JOIN scope_0275 s
    WHERE x.ordinal=1 AND (x.project_id=s.project_id OR x.family='channel' AND x.project_id=s.other_project_id)
  LOOP
    directory:=CASE r.family
      WHEN 'channel' THEN 'list_authorized_management_report_snapshots_v1'
      WHEN 'interest' THEN 'list_authorized_management_interest_report_snapshots_v1'
      WHEN 'current_city' THEN 'list_authorized_management_current_city_report_snapshots_v1'
      WHEN 'original_region' THEN 'list_authorized_management_original_region_report_snapshots_v1'
      WHEN 'consent' THEN 'list_authorized_management_follow_up_consent_snapshots_v1' END;
    reader:=CASE WHEN r.family='channel' THEN 'read_authorized_management_report_snapshot_v1'
      ELSE (SELECT f.reader FROM pg_temp.fixture_0164_families() f WHERE f.family=r.family) END;
    EXECUTE format('SELECT app_private.%I($1,$2,$3)',reader)
      INTO STRICT result USING r.actor_id,r.project_id,r.snapshot_id;
    IF result->>'result_status' IS DISTINCT FROM 'completed'
      OR result->'protected_report' IS DISTINCT FROM r.document
    THEN RAISE EXCEPTION '0276 % detail failed: %',r.family,result; END IF;
    EXECUTE format('SELECT app_private.%I($1,$2)',directory)
      INTO STRICT result USING r.actor_id,r.project_id;
    IF NOT EXISTS (SELECT FROM jsonb_array_elements(result->'snapshots') x WHERE x->>'snapshot_id'=r.snapshot_id::text)
    THEN RAISE EXCEPTION '0276 % directory failed: %',r.family,result; END IF;
    IF r.family='channel' THEN
      SELECT app_private.export_authorized_management_report_snapshot_v1(r.actor_id,r.project_id,r.snapshot_id) INTO result;
      IF result->>'result_status' IS DISTINCT FROM 'completed'
        OR result#>'{export_document,report}' IS DISTINCT FROM r.document
      THEN RAISE EXCEPTION '0276 channel export failed: %',result; END IF;
    END IF;
  END LOOP;
  FOR r IN SELECT s.actor_id,s.project_id,x.snapshot_id FROM scope_0275 s
    JOIN releases_0275 x ON x.project_id=s.other_project_id AND x.family='channel' AND x.ordinal=1
  LOOP
    SELECT app_private.read_authorized_management_report_snapshot_v1(r.actor_id,r.project_id,r.snapshot_id) INTO result;
    IF result->>'result_status' IS DISTINCT FROM 'not_found'
      OR result->>'requested_snapshot_id' IS DISTINCT FROM r.snapshot_id::text
      OR result->>'resolved_snapshot_id' IS NOT NULL
    THEN RAISE EXCEPTION '0276 cross-org detail failed: %',result; END IF;
    SELECT app_private.export_authorized_management_report_snapshot_v1(r.actor_id,r.project_id,r.snapshot_id) INTO result;
    IF result->>'result_status' IS DISTINCT FROM 'not_found'
      OR result->>'requested_snapshot_id' IS DISTINCT FROM r.snapshot_id::text
      OR result->>'resolved_snapshot_id' IS NOT NULL
    THEN RAISE EXCEPTION '0276 cross-org export failed: %',result; END IF;
  END LOOP;
  FOR r IN SELECT s.actor_id,p.project_id FROM scope_0275 s
    CROSS JOIN LATERAL unnest(ARRAY[s.project_id,s.other_project_id]) p(project_id)
  LOOP
    SELECT app_private.list_authorized_deidentified_location_anomalies_v1(r.actor_id,r.project_id) INTO result;
    IF result->>'project_id' IS DISTINCT FROM r.project_id::text
      OR jsonb_typeof(result->'anomalies') IS DISTINCT FROM 'array'
    THEN RAISE EXCEPTION '0276 anomaly directory failed: %',result; END IF;
  END LOOP;
END $reads$;

CREATE TEMP TABLE config_requests_0276(
  kind text,project_id uuid,request_id uuid,expected_version int,new_value text,
  requested_at_utc timestamptz,receipt jsonb);
DO $configure$
DECLARE s record; r record; request uuid; receipt jsonb; requested_at timestamptz;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR r IN SELECT * FROM (VALUES
    (s.project_id,1,false),(s.project_id,2,true),(s.other_project_id,0,true)
  ) v(project_id,expected_version,enabled)
  LOOP
    request:=gen_random_uuid();
    SELECT app_private.configure_management_follow_up_consent_opt_in_v1(
      s.actor_id,r.project_id,'follow_up_consent_ratio@1',request,r.expected_version,r.enabled) INTO receipt;
    IF receipt->>'project_id' IS DISTINCT FROM r.project_id::text
      OR receipt->>'version_number' IS DISTINCT FROM (r.expected_version+1)::text
      OR receipt->>'enabled' IS DISTINCT FROM r.enabled::text
      OR receipt->>'status' IS DISTINCT FROM (CASE WHEN r.enabled THEN 'enabled' ELSE 'not_enabled' END)
    THEN RAISE EXCEPTION '0276 opt-in configuration failed: %',receipt; END IF;
    INSERT INTO config_requests_0276 VALUES('opt_in',r.project_id,request,r.expected_version,r.enabled::text,NULL,receipt);
  END LOOP;
  FOR r IN SELECT * FROM (VALUES
    (s.project_id,'UTC'),(s.other_project_id,'America/Havana')
  ) v(project_id,zone)
  LOOP
    request:=gen_random_uuid();
    -- In synthetic mode this is after the synthetic cutoff and before expiry.
    requested_at:=CASE WHEN current_setting('fixture_0276.synthetic')='on'
      THEN transaction_timestamp()-interval '0.5 seconds' ELSE clock_timestamp() END;
    SELECT app_private.configure_project_reporting_time_zone_v1(
      request,s.actor_id,r.project_id,1,r.zone,requested_at) INTO receipt;
    IF receipt->>'project_id' IS DISTINCT FROM r.project_id::text
      OR receipt->>'change_request_id' IS DISTINCT FROM request::text
      OR receipt->>'requested_by_app_user_id' IS DISTINCT FROM s.actor_id::text
      OR receipt->>'version_number' IS DISTINCT FROM '2'
      OR receipt->>'reporting_time_zone' IS DISTINCT FROM r.zone
      OR NOT EXISTS (SELECT FROM app_private.project_reporting_time_zone_versions v
        WHERE v.change_request_id=request AND v.requested_at_utc=requested_at
          AND v.effective_from_utc>requested_at)
    THEN RAISE EXCEPTION '0276 zone configuration failed: %',receipt; END IF;
    INSERT INTO config_requests_0276 VALUES('zone',r.project_id,request,1,r.zone,requested_at,receipt);
  END LOOP;
END $configure$;

\if :{?seed_0226_joint_report_roles}
SET LOCAL fixture_0276.synthetic = 'off';
\else
SET LOCAL fixture_0276.synthetic = 'on';
DO $restore$ DECLARE original text; BEGIN
  FOR original IN SELECT definition FROM clock_0276 LOOP EXECUTE original; END LOOP;
END $restore$;
\endif
SET CONSTRAINTS ALL IMMEDIATE;
RELEASE SAVEPOINT seed_0276;
