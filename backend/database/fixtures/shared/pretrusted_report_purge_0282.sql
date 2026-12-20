-- The existing candidate must reject genuine pre-v2 history, before and
-- after either independent organization has reached its own purge deadline.
CREATE TEMP TABLE scope_0275 AS SELECT actor_id,cycle FROM scope_0282;
\ir legacy_publisher_catalog_0275.sql
CREATE TEMP VIEW candidate_schema_0282 AS
WITH relations AS (
  SELECT relation::oid AS id FROM history_relations_0275
  UNION ALL SELECT 'app_data.organization_memberships'::regclass
)
SELECT
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations r ON r.id=a.attrelid) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations r ON r.id=c.conrelid) AS constraints,
  (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN relations r ON r.id=t.tgrelid) AS triggers,
  (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) FROM pg_proc p WHERE
    p.oid IN (SELECT history_guard::oid FROM history_relations_0275 UNION ALL
      SELECT 'app_private.protect_membership_history_v1()'::regprocedure)) AS routines;
CREATE TEMP TABLE initial_schema_0282 AS TABLE candidate_schema_0282;
CREATE TEMP TABLE before_purge_0282 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP VIEW expiry_proofs_0282 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS member,to_jsonb(g) AS governance
FROM scope_0282 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE initial_proofs_0282 AS TABLE expiry_proofs_0282;

CREATE FUNCTION pg_temp.reject_legacy_0282() RETURNS void LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_legacy_publisher_0275(actor_id,cycle) FROM scope_0282;
    RAISE EXCEPTION '0282 candidate accepted history lacking trusted authorization';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0275 inconsistent legacy report source' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE changes_0275)
  THEN RAISE EXCEPTION '0282 candidate refusal left data or proofs changed'; END IF;
END
$reject$;
\ir legacy_publisher_transition_0275.sql
SELECT pg_temp.reject_legacy_0282();
ROLLBACK TO transition_0275;

-- Confirm the real finalizer still owns the full project and request
-- boundaries, including private v1 history with a migration-backfilled claim.
-- Capture the listed facts for all surviving roots, including unrelated
-- report history in a populated recovery database.
DO $report_inventory$
DECLARE queries text;
BEGIN
  SELECT string_agg(format('SELECT p.workspace_id,%L::text AS family,to_jsonb(t) AS document FROM %s t JOIN app_data.projects p USING(project_id)',
    c.relname,c.oid::regclass),' UNION ALL ' ORDER BY c.relname) INTO queries
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  JOIN pg_attribute a ON a.attrelid=c.oid AND a.attname='project_id' AND a.atttypid='uuid'::regtype AND NOT a.attisdropped
  WHERE n.nspname='app_private' AND c.relkind='r'
    AND (c.relname LIKE 'management_%' OR c.relname IN ('project_reporting_time_zone_versions','deidentified_location_anomaly_access_events'));
  EXECUTE 'CREATE TEMP VIEW report_history_0282 AS '||queries;
END
$report_inventory$;
CREATE TEMP VIEW scoped_history_0282 AS
SELECT w.workspace_id,'workspace'::text AS family,to_jsonb(w) AS document FROM app_data.workspaces w
UNION ALL SELECT p.workspace_id,'project',to_jsonb(p) FROM app_data.projects p
UNION ALL SELECT m.organization_workspace_id,'member',to_jsonb(m) FROM app_data.organization_memberships m
UNION ALL SELECT m.organization_workspace_id,'owner',to_jsonb(o) FROM app_data.organization_owner_assignments o
  JOIN app_data.organization_memberships m USING(organization_membership_id)
UNION ALL SELECT p.workspace_id,'project member',to_jsonb(pm) FROM app_data.project_memberships pm JOIN app_data.projects p USING(project_id)
UNION ALL SELECT p.workspace_id,'capability',to_jsonb(g) FROM app_data.management_report_capability_grants g
  JOIN app_data.project_memberships pm USING(project_membership_id) JOIN app_data.projects p USING(project_id)
UNION ALL SELECT * FROM report_history_0282;

CREATE FUNCTION pg_temp.purge_0282(organization uuid) RETURNS void LANGUAGE plpgsql AS $purge$
DECLARE s record; due record; completion record; project_ids uuid[]; requests uuid[];
  surviving jsonb; surviving_claims jsonb; expected_claims jsonb; saved jsonb; replay record; old_request record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  SELECT array_agg(project_id) INTO project_ids FROM app_data.projects WHERE workspace_id=organization;
  IF organization NOT IN (s.org_id,s.other_org_id) OR project_ids IS NULL
  THEN RAISE EXCEPTION '0282 purge scope not a synthetic organization'; END IF;
  SELECT * INTO STRICT due FROM app_private.request_organization_deletion_v1(s.owner_id,gen_random_uuid(),organization);
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.organization_deletion_current SET effective_at_utc=now()-interval '721 hours',purge_after_utc=now()-interval '1 hour'
  WHERE organization_workspace_id=organization;
  UPDATE app_private.organization_deletion_request_claims c SET effective_at_utc=d.effective_at_utc,purge_after_utc=d.purge_after_utc
  FROM app_private.organization_deletion_current d WHERE c.request_id=d.deletion_request_id AND d.organization_workspace_id=organization;
  UPDATE app_private.organization_deletion_audit_events a SET occurred_at_utc=d.effective_at_utc
  FROM app_private.organization_deletion_current d WHERE a.request_id=d.deletion_request_id AND d.organization_workspace_id=organization;
  UPDATE app_data.workspaces w SET deleted_at=d.effective_at_utc FROM app_private.organization_deletion_current d
  WHERE w.workspace_id=d.organization_workspace_id AND w.workspace_id=organization;
  SET LOCAL session_replication_role=origin;

  SELECT jsonb_agg(to_jsonb(h) ORDER BY h.family,h.document::text) INTO surviving
  FROM scoped_history_0282 h WHERE h.workspace_id IS DISTINCT FROM organization;
  SELECT array_agg(DISTINCT r.request_uuid) INTO requests FROM app_private.organization_purge_requests_v1(organization) r WHERE r.lock_rank=10;
  SELECT jsonb_agg(to_jsonb(c) ORDER BY c.release_request_id) INTO expected_claims
  FROM app_private.management_report_release_request_claims c WHERE c.release_request_id=ANY(requests);
  SELECT jsonb_agg(to_jsonb(c) ORDER BY c.release_request_id) INTO surviving_claims
  FROM app_private.management_report_release_request_claims c WHERE NOT (c.release_request_id=ANY(requests));
  IF requests IS NULL OR jsonb_array_length(expected_claims) IS DISTINCT FROM cardinality(requests)
    OR EXISTS (SELECT FROM legacy_0282 l WHERE l.project_id=ANY(project_ids) AND NOT (l.request_id=ANY(requests)))
  THEN RAISE EXCEPTION '0282 old release request set incomplete'; END IF;

  SELECT * INTO STRICT completion FROM app_private.finalize_organization_purge_v1(organization,due.deletion_request_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completion.deletion_request_id IS DISTINCT FROM due.deletion_request_id OR completion.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=organization)
    OR EXISTS (SELECT FROM app_data.projects WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.management_report_snapshots WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.management_report_release_attempts WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.management_report_release_v2_attempts WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.management_channel_week_v2_releases WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.management_report_release_request_claims WHERE release_request_id=ANY(requests))
    OR EXISTS (SELECT FROM jsonb_to_recordset(expected_claims) c(release_request_id uuid,release_family_id text)
      WHERE NOT EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t
        WHERE (t.request_uuid,t.claim_family,t.purge_completed_at_utc)=(c.release_request_id,c.release_family_id,completion.purge_completed_at_utc)))
    OR surviving IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(h) ORDER BY h.family,h.document::text) FROM scoped_history_0282 h)
    OR surviving_claims IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.release_request_id) FROM app_private.management_report_release_request_claims c)
    OR EXISTS (TABLE initial_proofs_0282 EXCEPT TABLE expiry_proofs_0282)
  THEN RAISE EXCEPTION '0282 independent real purge changed surviving roots or lost request evidence'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(organization,due.deletion_request_id);
  IF replay IS DISTINCT FROM completion OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0282 real purge replay changed state'; END IF;
  -- The legacy private request fence also applies to migration-backfilled
  -- claims. A still-active B cannot recreate a purged request.
  FOR old_request IN SELECT * FROM legacy_0282 l WHERE l.project_id=ANY(project_ids) AND l.actor_id=s.owner_id LOOP
    BEGIN
      PERFORM app_private.release_management_report_snapshot_v1(old_request.request_id,s.owner_id,old_request.project_id,
        'contact_sessions_by_channel_two_periods',1,'UTC',(old_request.attempt_document->>'data_cutoff_utc')::timestamptz,
        (old_request.attempt_document->>'requested_at_utc')::timestamptz);
      RAISE EXCEPTION '0282 purged old request recreated a private result';
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM<>'management report release idempotency conflict' THEN RAISE; END IF;
    END;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0282 purged private retry changed state'; END IF;
END
$purge$;

-- Only the nonmember history survives this branch. A has no membership
-- left anywhere, and the old report references still block the candidate.
SAVEPOINT member_org_first_0282;
SELECT pg_temp.purge_0282(org_id) FROM scope_0282;
DO $nonmember$
BEGIN
  IF EXISTS (SELECT FROM app_data.organization_memberships m JOIN scope_0282 s ON m.app_user_id=s.actor_id)
    OR (SELECT count(*) FROM app_private.management_report_release_attempts a JOIN scope_0282 s
      ON a.requested_by_app_user_id=s.actor_id AND a.project_id=s.foreign_project_id)<>2
  THEN RAISE EXCEPTION '0282 nonmember-only control incomplete'; END IF;
END
$nonmember$;
\ir legacy_publisher_transition_0275.sql
SELECT pg_temp.reject_legacy_0282();
ROLLBACK TO transition_0275;
ROLLBACK TO member_org_first_0282;

-- Only the member history survives this branch. Attributed membership and
-- grants existed at the claimed time; the old private release lacked a
-- trusted attempt, so the candidate still refuses the entire set.
SAVEPOINT foreign_org_first_0282;
SELECT pg_temp.purge_0282(other_org_id) FROM scope_0282;
DO $member_only$
BEGIN
  IF NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN scope_0282 s
      ON m.organization_membership_id=s.member_id AND m.app_user_id=s.actor_id)
    OR (SELECT count(*) FROM app_private.management_report_release_attempts a JOIN scope_0282 s
      ON a.requested_by_app_user_id=s.actor_id AND a.project_id=s.member_project_id)<>3
  THEN RAISE EXCEPTION '0282 member-only control incomplete'; END IF;
END
$member_only$;
\ir legacy_publisher_transition_0275.sql
SELECT pg_temp.reject_legacy_0282();
ROLLBACK TO transition_0275;
SELECT pg_temp.purge_0282(org_id) FROM scope_0282;
DO $retire$
DECLARE s record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0282;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id))
      IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0282 both authorized finalizations left account references'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=s.actor_id;
  DELETE FROM app_data.app_users WHERE app_user_id=s.actor_id;
  IF NOT FOUND OR EXISTS(TABLE initial_proofs_0282 EXCEPT TABLE expiry_proofs_0282)
  THEN RAISE EXCEPTION '0282 account retirement lost original completion evidence'; END IF;
END
$retire$;
ROLLBACK TO foreign_org_first_0282;

DO $rollback$
BEGIN
  IF (SELECT state FROM before_purge_0282) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE initial_schema_0282 EXCEPT TABLE candidate_schema_0282)
  THEN RAISE EXCEPTION '0282 rollback did not restore original facts and representation'; END IF;
END
$rollback$;
SELECT pg_temp.require_legacy_0282();
