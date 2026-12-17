\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

CREATE TEMP TABLE actors_0256 AS
SELECT label,c.* FROM (VALUES ('due'),('control')) input(label)
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0256.example',label) c;
CREATE TEMP TABLE projects_0256 AS
SELECT label AS tag,0 AS org_no,app_user_id,workspace_id,project_id FROM actors_0256
UNION ALL
SELECT 'due',n,p.app_user_id,p.workspace_id,p.project_id
FROM generate_series(1,2) n CROSS JOIN LATERAL app_data.create_personal_project_context(
  'https://synthetic-0256.example','due','0256 origin '||n) p;

CREATE TEMP TABLE attempts_0245 AS
SELECT p.tag,p.org_no,'unanswered'::text AS kind,s.attempt_id,s.command_id,p.app_user_id,result.*
FROM projects_0256 p CROSS JOIN generate_series(1,2) n
CROSS JOIN LATERAL (SELECT '0256-'||p.tag||'-'||p.org_no||'-'||n AS attempt_id,
  '0256-command-'||CASE WHEN p.tag='control' THEN 1 ELSE p.org_no END||'-'||n AS command_id) s
CROSS JOIN LATERAL app_data.apply_contact_attempt_submit(
  p.app_user_id,s.command_id,1,'contact.attempt.submit.v1','0256-device',
  s.attempt_id,0,jsonb_build_object('attemptId',s.attempt_id,'workspaceId',p.workspace_id,
    'projectId',p.project_id,'occurredAtUtc','2030-01-08T18:00:00Z',
    'occurredTimeZone','UTC','channel','voice_call')) result;
CREATE TEMP TABLE organizations_0256 AS
SELECT p.org_no,p.project_id,c.app_user_id AS owner_id,o.organization_workspace_id AS workspace_id
FROM projects_0256 p JOIN actors_0256 c ON c.label='control'
CROSS JOIN LATERAL app_private.create_organization_v1(c.app_user_id,gen_random_uuid(),'0256 org '||p.org_no) o
WHERE p.org_no>0;

-- Import only generated attempts and their feed rows. Both spaces have no
-- contacts. The personal attempts stay in their original personal project.
SET CONSTRAINTS ALL IMMEDIATE;
SET LOCAL session_replication_role=replica;
DELETE FROM app_data.user_current_projects WHERE project_id IN (SELECT project_id FROM organizations_0256);
UPDATE app_data.projects p SET workspace_id=o.workspace_id FROM organizations_0256 o WHERE p.project_id=o.project_id;
UPDATE app_data.contact_attempts a SET workspace_id=o.workspace_id FROM organizations_0256 o WHERE a.project_id=o.project_id;
UPDATE app_data.change_feed g SET workspace_id=o.workspace_id FROM organizations_0256 o WHERE g.project_id=o.project_id;
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL DEFERRED;

CREATE TEMP TABLE due_0256 AS SELECT app_user_id,gen_random_uuid() AS cycle FROM actors_0256 WHERE label='due';
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM due_0256;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM due_0256);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM due_0256);
SET LOCAL session_replication_role=origin;
\ir shared/accepted_contact_author_tables_0242.sql
\ir shared/attempt_author_setup_0245.sql

CREATE TEMP TABLE before_0256 AS TABLE attempt_rows_0245;
CREATE FUNCTION pg_temp.unlink_attempt_only_orgs_0256(actor uuid,cycle uuid)
RETURNS bigint LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE scope record; n bigint:=0;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  FOR scope IN
    SELECT DISTINCT a.workspace_id FROM app_data.contact_attempts a JOIN app_data.workspaces w USING(workspace_id)
    WHERE a.app_user_id=actor AND w.workspace_kind='organization'
      AND NOT EXISTS (SELECT FROM app_data.contacts c WHERE c.workspace_id=a.workspace_id)
    ORDER BY a.workspace_id
  LOOP
    n:=n+pg_temp.rekey_attempts_0245(actor,cycle,scope.workspace_id,gen_random_uuid());
  END LOOP;
  RETURN n;
END
$$;

DO $history$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state(); after_call jsonb;
BEGIN
  SELECT * INTO STRICT a FROM due_0256;
  IF (SELECT count(*) FROM before_0256)<>8
    OR (SELECT count(*) FROM attempts_0245 WHERE result_code='accepted' AND server_cursor IS NOT NULL)<>8
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id IN (SELECT workspace_id FROM organizations_0256))
  THEN RAISE EXCEPTION '0256 attempt-only controls missing'; END IF;
  BEGIN
    PERFORM pg_temp.rekey_attempts_0245(a.app_user_id,a.cycle,
      (SELECT workspace_id FROM projects_0256 WHERE tag='due' AND org_no=0),gen_random_uuid());
    RAISE EXCEPTION '0256 did not reject a personal workspace';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0245 missing organization author key' THEN RAISE; END IF;
  END;
  BEGIN
    IF pg_temp.unlink_attempt_only_orgs_0256(a.app_user_id,a.cycle)<>4 THEN RAISE EXCEPTION '0256 missing attempt scope'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0256',MESSAGE='synthetic late attempt failure';
  EXCEPTION WHEN SQLSTATE 'P0256' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0256 partial workspace update'; END IF;
  IF pg_temp.unlink_attempt_only_orgs_0256(a.app_user_id,a.cycle)<>4 THEN RAISE EXCEPTION '0256 wrong update count'; END IF;
  IF (SELECT count(*) FROM attempt_rows_0245)<>8
    OR EXISTS (TABLE before_0256 EXCEPT ALL TABLE attempt_rows_0245)
    OR (SELECT count(DISTINCT deleted_author_key) FROM app_data.contact_attempts
      WHERE workspace_id IN (SELECT workspace_id FROM organizations_0256))<>2
    OR EXISTS (SELECT FROM app_data.contact_attempts
      WHERE workspace_id IN (SELECT workspace_id FROM organizations_0256)
      GROUP BY workspace_id HAVING count(DISTINCT deleted_author_key)<>1
        OR count(*) FILTER (WHERE deleted_author_key IS NOT NULL AND app_user_id IS NULL AND linked_contact_id IS NULL)<>2)
    OR (SELECT count(*) FROM app_data.contact_attempts a1 JOIN attempts_0245 x USING(attempt_id)
      WHERE x.org_no=0 AND a1.app_user_id=x.app_user_id AND a1.deleted_author_key IS NULL)<>4
  THEN RAISE EXCEPTION '0256 scopes or attempt history changed'; END IF;
  after_call:=pg_temp.fixture_database_state();
  IF pg_temp.unlink_attempt_only_orgs_0256(a.app_user_id,a.cycle)<>0 THEN RAISE EXCEPTION '0256 nonzero replay'; END IF;
  IF after_call IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0256 unstable keys'; END IF;
END
$history$;

CREATE TEMP TABLE kept_0256 AS SELECT before.* FROM before_0256 before
JOIN attempts_0245 x USING(attempt_id) WHERE x.org_no<>1;
CREATE TEMP VIEW report_fixture_0227 AS
SELECT workspace_id,owner_id AS second_author_id FROM organizations_0256 WHERE org_no=1;
SET CONSTRAINTS ALL DEFERRED;
\ir shared/seed_organization_expiry_0233.sql
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS app_data.feed_attempt_0245,app_data.receipt_feed_0242 DEFERRED;
DO $purge$
DECLARE
  w uuid:=(SELECT workspace_id FROM report_fixture_0227);
  cycle uuid:=(SELECT deletion_request_id FROM purge_cycle_0233); receipt record; replay record;
BEGIN
  SELECT * INTO STRICT receipt FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF receipt IS DISTINCT FROM replay OR receipt.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE workspace_id=w)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE organization_id=w)
    OR (SELECT count(*) FROM attempt_rows_0245)<>6
    OR EXISTS (TABLE kept_0256 EXCEPT ALL TABLE attempt_rows_0245)
  THEN RAISE EXCEPTION '0256 purge removed another setting of the same actor'; END IF;
END
$purge$;
ROLLBACK;
