\set ON_ERROR_STOP on
-- Use the continuing owner for configuration and source data. The publishers
-- being retired have no other role in creating those facts.
SAVEPOINT seed_0273;
CREATE TEMP TABLE proof AS SELECT pg_temp.fixture_0164_seed('0273-'||gen_random_uuid()) AS context;
\ir report_sources_0237.sql
CREATE TEMP TABLE scope_0273 AS
SELECT (context->>'actor')::uuid AS owner_id,(context->>'workspace')::uuid AS org_id,
  (context->>'project')::uuid AS project_id,gen_random_uuid() AS sibling_id,
  org.organization_workspace_id AS other_org_id,gen_random_uuid() AS other_project_id
FROM proof CROSS JOIN LATERAL app_private.create_organization_v1(
  (context->>'actor')::uuid,gen_random_uuid(),'0273 continuing organization') org;
CREATE TEMP TABLE publishers_0273 AS
SELECT n,c.app_user_id,gen_random_uuid() AS cycle FROM generate_series(1,2) n
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0273.example.test','publisher-'||n) c;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT sibling_id,org_id,'0273 sibling' FROM scope_0273
UNION ALL SELECT other_project_id,other_org_id,'0273 continuing project' FROM scope_0273;
SELECT app_private.configure_project_reporting_time_zone_v1(gen_random_uuid(),s.owner_id,p,0,'UTC',now()-interval '3 hours')
FROM scope_0273 s CROSS JOIN LATERAL unnest(ARRAY[s.sibling_id,s.other_project_id]) p;

-- A prior, non-overlapping stint must get the same key as a rejoined member.
INSERT INTO app_data.organization_memberships
SELECT gen_random_uuid(),org_id,app_user_id,now()-interval '6 hours',now()-interval '4 hours'
FROM scope_0273 CROSS JOIN publishers_0273 WHERE n=1;
INSERT INTO app_data.organization_memberships
SELECT gen_random_uuid(),org_id,app_user_id,now()-interval '3 hours',NULL::timestamptz
FROM scope_0273 CROSS JOIN publishers_0273
UNION ALL SELECT gen_random_uuid(),other_org_id,app_user_id,now()-interval '3 hours',NULL::timestamptz
FROM scope_0273 CROSS JOIN publishers_0273 WHERE n=1;
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,p.project_id,now()-interval '2 hours',NULL
FROM app_data.organization_memberships m JOIN publishers_0273 a USING(app_user_id)
JOIN app_data.projects p ON p.workspace_id=m.organization_workspace_id CROSS JOIN scope_0273 s
WHERE m.inactive_from_utc IS NULL AND (a.n=1 OR p.project_id=s.project_id);
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,capability,now()-interval '1 hour',NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
JOIN publishers_0273 a USING(app_user_id)
CROSS JOIN (VALUES ('release_management_reports'),('view_anonymous_analytics')) grants(capability);

\if :{?seed_0226_joint_publishers}
-- A committed 0226 seed has the real clock and precedes the expiry transaction.
\else
-- In one rollback transaction, 0226 ends periods at transaction start, before
-- clock_timestamp() at release. Give only the synthetic seed an earlier clock.
-- Keep the resolver's actual locks, status, capability and period predicates.
SET LOCAL session_replication_role=replica;
UPDATE app_private.project_reporting_time_zone_versions SET
  requested_at_utc=now()-interval '3 hours',effective_from_utc=now()-interval '3 hours'
WHERE project_id=(SELECT project_id FROM scope_0273);
UPDATE app_data.canonical_region_tree_releases SET published_at_utc=now()-interval '2 hours'
WHERE tree_version IN (SELECT tree_version FROM sources_0237);
UPDATE app_data.canonical_region_tree_current_selections SET selected_at_utc=now()-interval '2 hours',
  recorded_at_utc=now()-interval '2 hours' WHERE selected_tree_version IN (SELECT tree_version FROM sources_0237);
SET LOCAL session_replication_role=origin;
CREATE TEMP TABLE clock_0273 AS SELECT pg_get_functiondef(
  'app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure) AS definition;
DO $clock$
DECLARE original text:=(SELECT definition FROM clock_0273);
BEGIN
  IF position('reference_at_utc = clock_timestamp();' IN original)=0 THEN RAISE EXCEPTION '0273 resolver drift'; END IF;
  EXECUTE replace(original,'reference_at_utc = clock_timestamp();',
    format('reference_at_utc = transaction_timestamp() - CASE WHEN requested_app_user_id=%L::uuid
      THEN interval ''2 seconds'' ELSE interval ''1 second'' END;', (SELECT app_user_id FROM publishers_0273 WHERE n=1)));
END
$clock$;
\endif

CREATE TEMP TABLE requests_0273 AS
SELECT a.n,a.app_user_id,s.project_id,f.family,gen_random_uuid() AS request_id
FROM publishers_0273 a CROSS JOIN scope_0273 s CROSS JOIN families_0273 f
WHERE a.n=1 OR f.family='channel'
UNION ALL SELECT n,app_user_id,p,'channel',gen_random_uuid()
FROM publishers_0273 CROSS JOIN scope_0273 s CROSS JOIN LATERAL unnest(ARRAY[s.sibling_id,s.other_project_id]) p WHERE n=1
UNION ALL SELECT 3,owner_id,project_id,family,gen_random_uuid() FROM scope_0273 CROSS JOIN families_0273;

DO $publish$
DECLARE r record; receipt jsonb;
BEGIN
  FOR r IN SELECT * FROM requests_0273 WHERE n<3 ORDER BY n,family,project_id LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||r.family||'_week_v2')
      INTO STRICT receipt USING r.request_id,r.app_user_id,r.project_id;
    IF receipt->>'result_status' IS DISTINCT FROM (CASE WHEN r.n=1 THEN 'approved_baseline' ELSE 'approved' END)
    THEN RAISE EXCEPTION '0273 % publication failed: %',r.family,receipt; END IF;
  END LOOP;
END
$publish$;
\if :{?seed_0226_joint_publishers}
\else
DO $restore$ BEGIN EXECUTE (SELECT definition FROM clock_0273); END $restore$;
\endif

DO $owner$
DECLARE r record; receipt jsonb;
BEGIN
  FOR r IN SELECT * FROM requests_0273 WHERE n=3 LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||r.family||'_week_v2')
      INTO STRICT receipt USING r.request_id,r.app_user_id,r.project_id;
    IF receipt->>'result_status' IS DISTINCT FROM 'approved'
    THEN RAISE EXCEPTION '0273 % successor failed: %',r.family,receipt; END IF;
  END LOOP;
END
$owner$;
SET CONSTRAINTS ALL IMMEDIATE;
