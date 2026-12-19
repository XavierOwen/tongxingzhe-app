-- Synthetic historical channel releases. The caller owns the transaction.
-- The v1 private writer predates trusted release authorization and accepts the
-- caller's actor and cutoff. These rows deliberately carry no v2 evidence.
\set ON_ERROR_STOP on
CREATE TEMP TABLE actor_0282 AS
SELECT a.app_user_id AS actor_id,b.app_user_id AS owner_id
FROM app_data.bootstrap_personal_context('https://synthetic-0282.example.test',gen_random_uuid()::text) a
CROSS JOIN app_data.bootstrap_personal_context('https://synthetic-0282.example.test',gen_random_uuid()::text) b;
CREATE TEMP TABLE scope_0282 AS
SELECT a.*,gen_random_uuid() AS org_id,gen_random_uuid() AS member_project_id,
  gen_random_uuid() AS other_org_id,gen_random_uuid() AS foreign_project_id,
  gen_random_uuid() AS trusted_project_id,gen_random_uuid() AS member_id,
  gen_random_uuid() AS owner_membership_id,gen_random_uuid() AS other_owner_membership_id,
  gen_random_uuid() AS cycle
FROM actor_0282 a;

INSERT INTO app_data.workspaces(workspace_id,workspace_kind,display_name)
SELECT org_id,'organization','0282 shared organization' FROM scope_0282
UNION ALL SELECT other_org_id,'organization','0282 owner organization' FROM scope_0282;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT member_project_id,org_id,'0282 shared project' FROM scope_0282
UNION ALL SELECT foreign_project_id,other_org_id,'0282 owner project' FROM scope_0282
UNION ALL SELECT trusted_project_id,org_id,'0282 clean project' FROM scope_0282;
INSERT INTO app_data.organization_memberships
SELECT member_id,org_id,actor_id,now()-interval '3 hours',NULL::timestamptz FROM scope_0282
UNION ALL SELECT owner_membership_id,org_id,owner_id,now()-interval '3 hours',NULL FROM scope_0282
UNION ALL SELECT other_owner_membership_id,other_org_id,owner_id,now()-interval '3 hours',NULL FROM scope_0282;

-- Organization ownership was introduced after the old release contract.
-- Install the same B-owned periods when running against the newer schema.
DO $owners$
BEGIN
  IF to_regclass('app_data.organization_owner_assignments') IS NOT NULL THEN
    EXECUTE $insert$
      INSERT INTO app_data.organization_owner_assignments(
        organization_owner_assignment_id,organization_membership_id,active_from_utc)
      SELECT gen_random_uuid(),owner_membership_id,transaction_timestamp() FROM scope_0282
      UNION ALL SELECT gen_random_uuid(),other_owner_membership_id,transaction_timestamp() FROM scope_0282
    $insert$;
    -- The owner writer requires transaction_timestamp() on INSERT. Backdate
    -- only these synthetic periods to cover the historical release times.
    SET LOCAL session_replication_role=replica;
    EXECUTE $backdate$
      UPDATE app_data.organization_owner_assignments SET active_from_utc=now()-interval '3 hours'
      WHERE organization_membership_id IN (SELECT owner_membership_id FROM scope_0282
        UNION ALL SELECT other_owner_membership_id FROM scope_0282)
    $backdate$;
    SET LOCAL session_replication_role=origin;
  END IF;
END
$owners$;

CREATE TEMP TABLE project_members_0282 AS
SELECT gen_random_uuid() AS project_membership_id,s.member_id AS organization_membership_id,
  s.member_project_id AS project_id FROM scope_0282 s
UNION ALL SELECT gen_random_uuid(),owner_membership_id,member_project_id FROM scope_0282
UNION ALL SELECT gen_random_uuid(),other_owner_membership_id,foreign_project_id FROM scope_0282
UNION ALL SELECT gen_random_uuid(),owner_membership_id,trusted_project_id FROM scope_0282;
INSERT INTO app_data.project_memberships
SELECT project_membership_id,organization_membership_id,project_id,now()-interval '2 hours',NULL
FROM project_members_0282;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),p.project_membership_id,c.capability,now()-interval '90 minutes',NULL
FROM project_members_0282 p CROSS JOIN
  (VALUES ('release_management_reports'),('view_anonymous_analytics')) c(capability);

DO $zones$
DECLARE s record; p uuid;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  FOREACH p IN ARRAY ARRAY[s.member_project_id,s.foreign_project_id,s.trusted_project_id] LOOP
    PERFORM app_private.configure_project_reporting_time_zone_v1(
      gen_random_uuid(),s.owner_id,p,0,'UTC',now()-interval '3 hours');
  END LOOP;
END
$zones$;

CREATE TEMP TABLE legacy_0282(
  project_id uuid,actor_id uuid,request_id uuid,snapshot_id uuid,receipt jsonb,document jsonb,
  attempt_document jsonb);
DO $publish$
DECLARE s record; r record; request uuid; result jsonb; snapshot uuid; doc jsonb; attempt jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  -- The foreign project's A release was accepted by the old private writer
  -- despite A having no membership. B's successor remains on that lineage.
  FOR r IN SELECT * FROM (VALUES
    (1,s.member_project_id,s.actor_id,70,'approved_baseline'),
    (2,s.member_project_id,s.actor_id,70,'blocked'),
    (3,s.member_project_id,s.actor_id,60,'approved'),
    (4,s.member_project_id,s.owner_id,50,'approved'),
    (5,s.foreign_project_id,s.actor_id,70,'approved_baseline'),
    (6,s.foreign_project_id,s.actor_id,70,'blocked'),
    (7,s.foreign_project_id,s.owner_id,50,'approved')
  ) v(ordinal,project_id,actor_id,minutes_ago,expected_status) ORDER BY ordinal LOOP
    request:=gen_random_uuid();
    result:=app_private.release_management_report_snapshot_v1(
      request,r.actor_id,r.project_id,'contact_sessions_by_channel_two_periods',1,'UTC',
      date_trunc('milliseconds',now()-make_interval(mins=>r.minutes_ago)),
      date_trunc('milliseconds',now()-make_interval(mins=>r.minutes_ago))+interval '1 second');
    IF result->>'result_status' IS DISTINCT FROM r.expected_status
    THEN RAISE EXCEPTION '0282 legacy release % expected %, received %',r.ordinal,r.expected_status,result; END IF;
    snapshot:=(result->>'released_snapshot_id')::uuid;
    doc:=NULL;
    IF snapshot IS NOT NULL THEN
      SELECT to_jsonb(t) INTO STRICT doc FROM app_private.management_report_snapshots t WHERE t.snapshot_id=snapshot;
    END IF;
    SELECT to_jsonb(t) INTO STRICT attempt FROM app_private.management_report_release_attempts t
      WHERE t.release_request_id=request;
    INSERT INTO legacy_0282 VALUES(r.project_id,r.actor_id,request,snapshot,result,doc,attempt);
  END LOOP;
END
$publish$;
DO $verify$
DECLARE s record; p uuid; capability text; evidence jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  FOREACH p IN ARRAY ARRAY[s.member_project_id,s.foreign_project_id,s.trusted_project_id] LOOP
    FOREACH capability IN ARRAY ARRAY['release_management_reports','view_anonymous_analytics'] LOOP
      evidence:=app_private.resolve_management_report_authorization_v1(s.owner_id,p,capability);
      IF evidence->>'capability_id' IS DISTINCT FROM capability
      THEN RAISE EXCEPTION '0282 owner authorization differs'; END IF;
    END LOOP;
  END LOOP;
  FOREACH capability IN ARRAY ARRAY['release_management_reports','view_anonymous_analytics'] LOOP
    evidence:=app_private.resolve_management_report_authorization_v1(s.actor_id,s.member_project_id,capability);
    IF evidence->>'capability_id' IS DISTINCT FROM capability
    THEN RAISE EXCEPTION '0282 member authorization differs'; END IF;
    BEGIN
      PERFORM app_private.resolve_management_report_authorization_v1(s.actor_id,s.foreign_project_id,capability);
      RAISE EXCEPTION '0282 foreign member unexpectedly authorized';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  IF (SELECT count(*) FROM legacy_0282)<>7
    OR (SELECT count(*) FROM legacy_0282 WHERE snapshot_id IS NOT NULL)<>5
    OR (SELECT count(*) FROM legacy_0282 WHERE snapshot_id IS NULL AND receipt->>'result_status'='blocked')<>2
    OR EXISTS (SELECT FROM legacy_0282 l JOIN scope_0282 z ON l.project_id=z.trusted_project_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships m JOIN scope_0282 z
      ON m.app_user_id=z.actor_id AND m.organization_workspace_id=z.other_org_id)
  THEN RAISE EXCEPTION '0282 historical seed differs'; END IF;
END
$verify$;
