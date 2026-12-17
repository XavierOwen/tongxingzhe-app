-- Reverse the 0247 ordering: purge both organizations before account expiry.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\set subject_0221 'fixture-0251-personal-control'
\ir shared/seed_0221_pending_contacts.sql
\set subject_0226 'fixture-0251-membership'
\ir shared/seed_0226_memberships.sql
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0226;

CREATE TEMP TABLE orgs_0251 AS
SELECT q.ordinal,q.workspace_id,r.deletion_request_id
FROM actor_0226 a CROSS JOIN LATERAL (VALUES (1,a.org_id),(2,a.second_org_id)) q(ordinal,workspace_id)
CROSS JOIN LATERAL app_private.request_organization_deletion_v1(a.other_id,gen_random_uuid(),q.workspace_id) r;

DO $setup$
BEGIN
  IF (SELECT count(*) FROM app_data.organization_memberships m JOIN actor_0226 a
      ON m.app_user_id=a.app_user_id WHERE m.inactive_from_utc IS NULL)<>2
    OR (SELECT count(*) FROM app_data.project_memberships p JOIN app_data.organization_memberships m
      USING(organization_membership_id) JOIN actor_0226 a ON m.app_user_id=a.app_user_id
      WHERE p.inactive_from_utc IS NULL)<>2
    OR NOT EXISTS (SELECT FROM app_data.workspaces w JOIN actor_0226 a
      ON w.personal_owner_app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0251 missing initial membership or personal workspace'; END IF;
END
$setup$;

-- Advance only the synthetic organization cycles. The account remains pending.
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current c
SET effective_at_utc=transaction_timestamp()-interval '721 hours',
    purge_after_utc=transaction_timestamp()-interval '1 hour'
FROM orgs_0251 o WHERE c.organization_workspace_id=o.workspace_id;
UPDATE app_private.organization_deletion_request_claims r
SET effective_at_utc=c.effective_at_utc,purge_after_utc=c.purge_after_utc
FROM app_private.organization_deletion_current c JOIN orgs_0251 o ON o.workspace_id=c.organization_workspace_id
WHERE r.request_id=c.deletion_request_id;
UPDATE app_private.organization_deletion_audit_events e SET occurred_at_utc=c.effective_at_utc
FROM app_private.organization_deletion_current c JOIN orgs_0251 o ON o.workspace_id=c.organization_workspace_id
WHERE e.request_id=c.deletion_request_id;
UPDATE app_data.workspaces w SET deleted_at=c.effective_at_utc
FROM app_private.organization_deletion_current c JOIN orgs_0251 o ON o.workspace_id=c.organization_workspace_id
WHERE w.workspace_id=c.organization_workspace_id;
SET LOCAL session_replication_role=origin;

DO $organizations$
DECLARE a record; o record; first_result record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF (SELECT count(*) FROM orgs_0251)<>2 THEN RAISE EXCEPTION '0251 missing organization cycles'; END IF;
  FOR o IN SELECT * FROM orgs_0251 ORDER BY ordinal LOOP
    SELECT * INTO STRICT first_result FROM app_private.finalize_organization_purge_v1(o.workspace_id,o.deletion_request_id);
    saved:=pg_temp.fixture_database_state();
    SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(o.workspace_id,o.deletion_request_id);
    IF first_result IS DISTINCT FROM replay OR replay.purge_completed_at_utc IS NULL
      OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
      OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=o.workspace_id)
      OR EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_workspace_id=o.workspace_id)
    THEN RAISE EXCEPTION '0251 organization purge or replay incomplete'; END IF;
  END LOOP;
  IF EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.account_membership_end_completions_v1 WHERE deletion_request_id=a.cycle)
    OR NOT EXISTS (SELECT FROM app_private.account_deletion_current WHERE app_user_id=a.app_user_id AND deletion_request_id=a.cycle)
    OR (SELECT count(*) FROM app_private.organization_purge_request_tombstones t JOIN orgs_0251 matched_org
        ON t.request_uuid=matched_org.deletion_request_id WHERE t.claim_family='organization-deletion-request')<>2
  THEN RAISE EXCEPTION '0251 account was not pending with empty membership scope'; END IF;
  saved:=pg_temp.fixture_database_state();
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0251 accepted premature account expiry after both organization purges';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'account expiry not due' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0251 premature expiry changed history'; END IF;
END
$organizations$;

\ir shared/account_restore_after_org_purge_0257.sql

-- Advance the account only after the two organization purges.

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0226);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0226);
SET LOCAL session_replication_role=origin;
CREATE TEMP TABLE before_0251 AS SELECT pg_temp.fixture_database_state() AS state;

DO $account$
DECLARE a record; control record; first_result record; replay record; saved jsonb; prior jsonb; relation text;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT control FROM actor_0221;
  SELECT state INTO STRICT prior FROM before_0251;
  SELECT * INTO STRICT first_result FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  saved:=pg_temp.fixture_database_state();
  -- The unrelated personal contact history and organization tombstones must
  -- survive byte-for-byte. This fixture gives the expiring account no contacts.
  FOREACH relation IN ARRAY ARRAY[
    'app_data.contacts','app_data.contact_revisions','app_data.contact_revision_conflicts',
    'app_data.processed_commands','app_data.change_feed','app_data.contact_audit_events',
    'app_data.external_identities','app_private.organization_purge_request_tombstones',
    'app_private.account_deletion_audit_events'
  ] LOOP
    IF saved->relation IS DISTINCT FROM prior->relation THEN
      RAISE EXCEPTION '0251 changed preserved history %',relation;
    END IF;
  END LOOP;
  FOR relation IN SELECT key FROM jsonb_each(prior)
    WHERE key LIKE '%\_audit\_events' ESCAPE '\' OR key LIKE '%\_tombstones' ESCAPE '\'
      OR key IN ('app_private.account_deletion_request_claims','app_private.account_deletion_restore_claims')
  LOOP
    IF saved->relation IS DISTINCT FROM prior->relation THEN
      RAISE EXCEPTION '0251 changed immutable history %',relation;
    END IF;
  END LOOP;
  IF first_result.deletion_request_id IS DISTINCT FROM a.cycle
    OR first_result.workspace_purged_at_utc IS NULL
    OR first_result.workspace_purged_at_utc < transaction_timestamp()
    OR first_result.workspace_purged_at_utc > clock_timestamp()
    OR first_result.memberships_ended_at_utc IS DISTINCT FROM transaction_timestamp()
    OR NOT EXISTS (SELECT FROM app_private.account_membership_end_completions_v1
      WHERE deletion_request_id=a.cycle AND ended_at_utc=first_result.memberships_ended_at_utc)
    OR NOT EXISTS (SELECT FROM app_private.personal_workspace_purge_completions_v1
      WHERE deletion_request_id=a.cycle AND purged_at_utc=first_result.workspace_purged_at_utc)
    OR (SELECT count(*) FROM app_private.account_membership_end_completions_v1 WHERE deletion_request_id=a.cycle)<>1
    OR (SELECT count(*) FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id=a.cycle)<>1
    OR (SELECT count(*) FROM app_private.account_governance_unlink_completions_v1 WHERE deletion_request_id=a.cycle)<>1
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=control.workspace_id)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=a.other_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0251 empty-scope account expiry incomplete'; END IF;
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF first_result IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0251 account replay changed history'; END IF;
END
$account$;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
