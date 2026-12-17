-- SQL-only rehearsal of the foreign-key boundary after 0227.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set subject_0221 'fixture-0246-personal'
\ir shared/seed_0221_pending_contacts.sql
\set subject_0226 'fixture-0246-membership'
\ir shared/seed_0226_memberships.sql
CREATE TEMP TABLE retired_0246 AS SELECT a.*,gen_random_uuid() AS old_cycle,gen_random_uuid() AS restore_request
FROM actor_0221 a;
SELECT app_private.request_account_deletion_v1(app_user_id,old_cycle) FROM retired_0246;
SELECT app_private.restore_account_v1(app_user_id,restore_request,old_cycle) FROM retired_0246;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM retired_0246;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0226;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id IN (SELECT app_user_id FROM retired_0246 UNION ALL SELECT app_user_id FROM actor_0226);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM retired_0246 UNION ALL SELECT cycle FROM actor_0226);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM retired_0246;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM actor_0226;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE receipt_0246 AS
SELECT w.*,m.ended_at_utc FROM app_private.personal_workspace_purge_completions_v1 w
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
WHERE deletion_request_id IN (SELECT cycle FROM retired_0246 UNION ALL SELECT cycle FROM actor_0226);
CREATE TEMP TABLE lifecycle_audit_0246 AS
SELECT e.* FROM app_private.account_deletion_audit_events e
WHERE e.deletion_request_id IN (SELECT cycle FROM retired_0246 UNION ALL SELECT old_cycle FROM retired_0246);

DO $rows$
DECLARE
  personal record; member record; found_constraint text; original jsonb;
  request_evidence jsonb; restore_evidence jsonb;
BEGIN
  SELECT * INTO STRICT personal FROM retired_0246;
  SELECT * INTO STRICT member FROM actor_0226;
  IF (SELECT jsonb_object_agg(table_name,reference_count)
    FROM pg_temp.direct_account_fk_counts_0254(personal.app_user_id))
      IS DISTINCT FROM '{"external_identities": 1}'::jsonb
    OR NOT EXISTS (SELECT FROM pg_temp.direct_account_fk_counts_0254(member.app_user_id)
      WHERE schema_name='app_data' AND table_name='organization_memberships'
        AND column_name='app_user_id' AND reference_count=2)
  THEN RAISE EXCEPTION '0254 retirement prerequisite differs from direct constraints'; END IF;
  original:=pg_temp.fixture_database_state();
  IF (SELECT count(*) FROM receipt_0246)<>2 OR (SELECT count(*) FROM lifecycle_audit_0246)<>3
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id IN (personal.app_user_id,member.app_user_id))
    OR (SELECT count(*) FROM app_data.organization_memberships WHERE app_user_id=member.app_user_id AND inactive_from_utc IS NOT NULL)<>2
  THEN RAISE EXCEPTION '0246 expiry setup incomplete'; END IF;

  BEGIN
    DELETE FROM app_data.app_users WHERE app_user_id=personal.app_user_id;
    RAISE EXCEPTION '0246 missing external identity protection';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS found_constraint=CONSTRAINT_NAME;
    IF found_constraint<>'external_identities_app_user_id_fkey' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_data.external_identities WHERE app_user_id=member.app_user_id;
    DELETE FROM app_data.app_users WHERE app_user_id=member.app_user_id;
    RAISE EXCEPTION '0246 missing membership history protection';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS found_constraint=CONSTRAINT_NAME;
    IF found_constraint<>'organization_memberships_app_user_id_fkey' THEN RAISE; END IF;
  END;
  IF original IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0246 blocked row deletion left partial lifecycle changes'; END IF;

  SELECT jsonb_agg(to_jsonb(c)-'actor_app_user_id' ORDER BY request_id)
    INTO request_evidence FROM app_private.account_deletion_request_claims c
    WHERE c.actor_app_user_id=personal.app_user_id;
  SELECT to_jsonb(c)-'actor_app_user_id' INTO STRICT restore_evidence
    FROM app_private.account_deletion_restore_claims c WHERE request_id=personal.restore_request;

  -- Simulate the bridge having no remaining mapping. The actual provider is
  -- outside this database, so this operation does not certify account erasure.
  DELETE FROM app_data.external_identities WHERE app_user_id=personal.app_user_id;
  IF EXISTS (SELECT FROM pg_temp.direct_account_fk_counts_0254(personal.app_user_id))
  THEN RAISE EXCEPTION '0254 unexpected direct blocker after mapping was removed'; END IF;
  DELETE FROM app_data.app_users WHERE app_user_id=personal.app_user_id;
  IF EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=personal.app_user_id)
    OR EXISTS (SELECT FROM app_private.account_deletion_current WHERE app_user_id=personal.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.external_identities WHERE app_user_id=member.app_user_id)
    OR (SELECT count(*) FROM app_private.account_deletion_request_claims
      WHERE request_id IN (personal.cycle,personal.old_cycle) AND actor_app_user_id IS NULL)<>2
    OR request_evidence IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(c)-'actor_app_user_id' ORDER BY request_id)
         FROM app_private.account_deletion_request_claims c WHERE request_id IN (personal.cycle,personal.old_cycle))
    OR NOT EXISTS (SELECT FROM app_private.account_deletion_restore_claims c WHERE request_id=personal.restore_request
         AND actor_app_user_id IS NULL AND to_jsonb(c)-'actor_app_user_id'=restore_evidence)
    OR EXISTS (TABLE lifecycle_audit_0246 EXCEPT ALL TABLE app_private.account_deletion_audit_events)
    OR EXISTS (TABLE receipt_0246 EXCEPT ALL
         SELECT w.*,m.ended_at_utc FROM app_private.personal_workspace_purge_completions_v1 w
         JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id))
  THEN RAISE EXCEPTION '0246 unexpected history after account deletion'; END IF;

  original:=pg_temp.fixture_database_state();
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(personal.app_user_id,personal.cycle);
    RAISE EXCEPTION '0246 deleted account replay did not require live account';
  EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'account expiry forbidden' THEN RAISE; END IF; END;
  IF original IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0246 replay changed records'; END IF;
END
$rows$;
\ir shared/retire_after_organization_history_0247.sql
ROLLBACK;
