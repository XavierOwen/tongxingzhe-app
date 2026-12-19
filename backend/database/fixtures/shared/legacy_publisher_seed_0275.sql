-- Synthetic only. The caller owns the transaction, expiry and any upgrade boundary.
SAVEPOINT seed_0275;
\if :{?seed_cross_family_0281}
\if :{?seed_0226_legacy_publisher}
\else
\ir cross_family_owner_clock_0284.sql
\endif
\endif
CREATE TEMP TABLE proof AS SELECT pg_temp.fixture_0164_seed('0275-'||gen_random_uuid()) AS context;
\if :{?seed_cross_family_0281}
\if :{?seed_0226_legacy_publisher}
\else
DO $restore$ DECLARE original text;
BEGIN
  FOR original IN SELECT definition FROM owner_clock_0284 LOOP EXECUTE original; END LOOP;
  IF EXISTS (SELECT FROM owner_clock_0284 WHERE pg_get_functiondef(oid) IS DISTINCT FROM definition)
  THEN RAISE EXCEPTION '0284 initial owner clock definitions did not return'; END IF;
END $restore$;
\endif
\endif
\ir report_sources_0237.sql

CREATE TEMP TABLE scope_0275 AS
SELECT (context->>'actor')::uuid AS owner_id,(context->>'workspace')::uuid AS org_id,
  (context->>'project')::uuid AS project_id,o.organization_workspace_id AS other_org_id,
  gen_random_uuid() AS other_project_id,r.app_user_id AS actor_id,gen_random_uuid() AS cycle
FROM proof CROSS JOIN LATERAL app_private.create_organization_v1(
  (context->>'actor')::uuid,gen_random_uuid(),'0275 continuing organization') o
CROSS JOIN LATERAL app_data.bootstrap_personal_context(
  'https://synthetic-0275.example.test',gen_random_uuid()::text) r;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT other_project_id,other_org_id,'0275 other project' FROM scope_0275;
SELECT app_private.configure_project_reporting_time_zone_v1(
  gen_random_uuid(),owner_id,other_project_id,0,'UTC',now()-interval '3 hours') FROM scope_0275;

-- The continuing owner configured the project and canonical source data.
-- Move only synthetic authorization intervals and configuration evidence.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '3 hours'
WHERE app_user_id=(SELECT owner_id FROM scope_0275)
  AND organization_workspace_id IN (SELECT org_id FROM scope_0275 UNION ALL SELECT other_org_id FROM scope_0275);
SET LOCAL session_replication_role=origin;
INSERT INTO app_data.organization_memberships
SELECT gen_random_uuid(),o,actor_id,now()-interval '3 hours',NULL
FROM scope_0275 CROSS JOIN LATERAL unnest(ARRAY[org_id,other_org_id]) o;
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,p.project_id,now()-interval '2 hours',NULL
FROM app_data.organization_memberships m JOIN scope_0275 s ON m.app_user_id=s.actor_id
JOIN app_data.projects p ON p.workspace_id=m.organization_workspace_id
WHERE p.project_id IN (s.project_id,s.other_project_id);
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,s.other_project_id,now()-interval '2 hours',NULL
FROM app_data.organization_memberships m CROSS JOIN scope_0275 s
WHERE m.app_user_id=s.owner_id AND m.organization_workspace_id=s.other_org_id;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,c.capability,now()-interval '1 hour',NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
CROSS JOIN scope_0275 s CROSS JOIN
  (VALUES ('release_management_reports'),('view_anonymous_analytics'),('export_management_reports'),('view_deidentified_anomalies')) c(capability)
WHERE m.app_user_id=s.actor_id AND pm.project_id IN (s.project_id,s.other_project_id)
  OR m.app_user_id=s.owner_id AND pm.project_id=s.other_project_id;
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_owner_assignments SET active_from_utc=now()-interval '3 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT owner_id FROM scope_0275)
    AND organization_workspace_id IN (SELECT org_id FROM scope_0275 UNION ALL SELECT other_org_id FROM scope_0275));
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT owner_id FROM scope_0275)
    AND organization_workspace_id IN (SELECT org_id FROM scope_0275 UNION ALL SELECT other_org_id FROM scope_0275));
UPDATE app_data.management_report_capability_grants SET active_from_utc=now()-interval '1 hour'
WHERE project_membership_id IN (SELECT pm.project_membership_id FROM app_data.project_memberships pm
  JOIN app_data.organization_memberships m USING(organization_membership_id)
  WHERE m.app_user_id=(SELECT owner_id FROM scope_0275)
    AND m.organization_workspace_id IN (SELECT org_id FROM scope_0275 UNION ALL SELECT other_org_id FROM scope_0275));
UPDATE app_private.project_reporting_time_zone_versions SET requested_at_utc=now()-interval '3 hours',
  effective_from_utc=now()-interval '3 hours'
WHERE project_id IN (SELECT project_id FROM scope_0275 UNION ALL SELECT other_project_id FROM scope_0275);
UPDATE app_data.canonical_region_tree_releases SET published_at_utc=now()-interval '2 hours'
WHERE tree_version IN (SELECT tree_version FROM sources_0237);
UPDATE app_data.canonical_region_tree_current_selections SET selected_at_utc=now()-interval '2 hours',
  recorded_at_utc=now()-interval '2 hours' WHERE selected_tree_version IN (SELECT tree_version FROM sources_0237);
SET LOCAL session_replication_role=origin;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,'export_management_reports',now()-interval '1 hour',NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
JOIN scope_0275 s ON s.owner_id=m.app_user_id AND s.project_id=pm.project_id;

\if :{?seed_cross_family_0281}
\ir cross_family_contact_seed_0281.sql
\endif

-- A fresh single transaction later ends membership at transaction_timestamp().
-- Advance a synthetic resolver clock for each real release and declaration.
-- A real pre-upgrade seed instead uses the unmodified wall clock.
\if :{?seed_0226_legacy_publisher}
\else
CREATE TEMP TABLE clock_0275 AS SELECT pg_get_functiondef(
  'app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure) AS definition;
DO $clock$ DECLARE original text:=(SELECT definition FROM clock_0275);
BEGIN
  IF position('reference_at_utc = clock_timestamp();' IN original)=0 THEN RAISE EXCEPTION '0275 resolver drift'; END IF;
  EXECUTE replace(original,'reference_at_utc = clock_timestamp();',
    'reference_at_utc = current_setting(''fixture_0275.clock'')::timestamptz;');
END $clock$;
\endif

CREATE TEMP TABLE releases_0275(
  family text,project_id uuid,ordinal int,actor_id uuid,request_id uuid,snapshot_id uuid,receipt jsonb,document jsonb);
CREATE TEMP TABLE replacements_0275(
  family text,project_id uuid,ordinal int,actor_id uuid,request_id uuid,superseded_id uuid,replacement_id uuid,reason text,receipt jsonb);
DO $publish$
DECLARE s record; f record; p uuid; n integer; actor uuid; request uuid; receipt jsonb; document jsonb;
  snapshot uuid; first_id uuid; second_id uuid; third_id uuid; old_id uuid; new_id uuid;
  tick integer:=0; reference_at timestamptz; evidence jsonb; valid boolean;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR f IN SELECT * FROM families_0275 ORDER BY family LOOP
    FOR p IN SELECT s.project_id UNION ALL SELECT s.other_project_id WHERE f.family='channel' LOOP
      -- Leave the latest release with the retiring publisher so that the
      -- successor must later compare against archived authorship.
      FOR n IN 1..(CASE WHEN p=s.project_id THEN 5 ELSE 3 END) LOOP
        tick:=tick+1;
        reference_at:=transaction_timestamp()-interval '60 seconds'+tick*interval '1 second';
        PERFORM set_config('fixture_0275.clock',reference_at::text,true);
        actor:=CASE WHEN n%2=1 THEN s.actor_id ELSE s.owner_id END;
        request:=gen_random_uuid();
        EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',f.release_function)
          INTO STRICT receipt USING request,actor,p,f.report_id;
        IF receipt->>'result_status' IS DISTINCT FROM (CASE WHEN n=1 THEN 'approved_baseline' ELSE 'approved' END)
          OR receipt->>'released_snapshot_id' IS NULL
        THEN RAISE EXCEPTION '0275 % release % failed: %',f.family,n,receipt; END IF;
        snapshot:=(receipt->>'released_snapshot_id')::uuid;
        SELECT protected_report INTO STRICT document FROM app_private.management_report_snapshots WHERE snapshot_id=snapshot;
        EXECUTE format('SELECT EXISTS (SELECT FROM %s WHERE release_request_id=$1
          AND requested_by_app_user_id=$2 AND project_id=$3 AND released_snapshot_id=$4
          AND result_document=$5)',f.attempt_relation)
          INTO valid USING request,actor,p,snapshot,receipt;
        IF NOT valid THEN RAISE EXCEPTION '0275 % missing release evidence %',f.family,n; END IF;
        evidence:=app_private.resolve_management_report_authorization_v1(actor,p,'release_management_reports');
        IF NOT EXISTS (
          SELECT FROM app_private.management_report_snapshots rs
          JOIN app_data.organization_memberships m ON m.organization_membership_id=(evidence->>'organization_membership_id')::uuid
          JOIN app_data.project_memberships pm ON pm.project_membership_id=(evidence->>'project_membership_id')::uuid
          JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=(evidence->>'capability_grant_id')::uuid
          WHERE rs.snapshot_id=snapshot AND rs.created_by_app_user_id=actor AND rs.project_id=p
            AND m.app_user_id=actor AND m.organization_workspace_id=(CASE WHEN p=s.project_id THEN s.org_id ELSE s.other_org_id END)
            AND pm.organization_membership_id=m.organization_membership_id AND pm.project_id=p
            AND g.project_membership_id=pm.project_membership_id AND g.capability_id='release_management_reports'
            AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> rs.data_cutoff_utc
            AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> rs.data_cutoff_utc
            AND tstzrange(g.active_from_utc,g.inactive_from_utc,'[)') @> rs.data_cutoff_utc
            AND (n=1 OR rs.data_cutoff_utc>(
              SELECT previous.data_cutoff_utc FROM app_private.management_report_snapshots previous
              JOIN releases_0275 prior ON prior.snapshot_id=previous.snapshot_id
              WHERE prior.family=f.family AND prior.project_id=p AND prior.ordinal=n-1))
        ) THEN RAISE EXCEPTION '0275 invalid % release attribution or time %',f.family,n; END IF;
        INSERT INTO releases_0275 VALUES(f.family,p,n,actor,request,snapshot,receipt,document);
        PERFORM pg_sleep(0.01);
      END LOOP;
      FOR n IN 1..(CASE WHEN p=s.project_id THEN 2 ELSE 1 END) LOOP
        tick:=tick+1;
        reference_at:=transaction_timestamp()-interval '60 seconds'+tick*interval '1 second';
        PERFORM set_config('fixture_0275.clock',reference_at::text,true);
        actor:=CASE WHEN n=1 THEN s.actor_id ELSE s.owner_id END;
        SELECT snapshot_id INTO STRICT old_id FROM releases_0275 WHERE family=f.family AND project_id=p AND ordinal=n;
        SELECT snapshot_id INTO STRICT new_id FROM releases_0275 WHERE family=f.family AND project_id=p AND ordinal=n+1;
        request:=gen_random_uuid();
        EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,$5,$6)',f.replacement_function)
          INTO STRICT receipt USING request,actor,p,old_id,new_id,f.reason;
        IF receipt->>'result_status' IS DISTINCT FROM 'completed'
          OR receipt->>'replacement_request_id' IS DISTINCT FROM request::text
        THEN RAISE EXCEPTION '0275 % replacement % failed: %',f.family,n,receipt; END IF;
        EXECUTE format('SELECT EXISTS (SELECT FROM %s r
          JOIN app_data.organization_memberships m USING (organization_membership_id)
          JOIN app_data.project_memberships pm USING (project_membership_id)
          JOIN app_data.management_report_capability_grants g USING (capability_grant_id)
          WHERE r.replacement_request_id=$1 AND r.requested_by_app_user_id=$2 AND r.project_id=$3
            AND r.superseded_snapshot_id=$4 AND r.replacement_snapshot_id=$5
            AND r.replacement_reason_code=$6 AND r.result_document=$7
            AND m.app_user_id=$2 AND m.organization_workspace_id=r.organization_workspace_id
            AND pm.organization_membership_id=m.organization_membership_id AND pm.project_id=$3
            AND g.project_membership_id=pm.project_membership_id AND g.capability_id=''release_management_reports''
            AND tstzrange(m.active_from_utc,m.inactive_from_utc,''[)'') @> r.authorization_reference_at_utc
            AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,''[)'') @> r.authorization_reference_at_utc
            AND tstzrange(g.active_from_utc,g.inactive_from_utc,''[)'') @> r.authorization_reference_at_utc
            AND r.declared_at_utc >= (SELECT data_cutoff_utc FROM app_private.management_report_snapshots WHERE snapshot_id=$5))',
          f.replacement_relation)
          INTO valid USING request,actor,p,old_id,new_id,f.reason,receipt;
        IF NOT valid THEN RAISE EXCEPTION '0275 % invalid replacement evidence %',f.family,n; END IF;
        INSERT INTO replacements_0275 VALUES(f.family,p,n,actor,request,old_id,new_id,f.reason,receipt);
        PERFORM pg_sleep(0.01);
      END LOOP;
    END LOOP;
  END LOOP;
END
$publish$;
\if :{?seed_0226_legacy_publisher}
\else
DO $restore$ BEGIN EXECUTE (SELECT definition FROM clock_0275); END $restore$;
\endif
SET CONSTRAINTS ALL IMMEDIATE;
RELEASE SAVEPOINT seed_0275;
