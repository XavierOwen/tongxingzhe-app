\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?check_0226_rejoined_member}
CREATE TEMP TABLE membership_scope_0263 AS TABLE public.fixture_0226_rejoined_member;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
  THEN RAISE EXCEPTION '0263 requires an upgraded 0227 database'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE membership_scope_0263 AS
SELECT member.app_user_id,member.workspace_id,owner.app_user_id AS owner_id,
  organization.organization_workspace_id,organization.organization_membership_id AS owner_membership_id,
  gen_random_uuid() AS cycle,gen_random_uuid() AS leave_request_id,
  NULL::uuid AS former_membership_id,NULL::uuid AS current_membership_id
FROM app_data.bootstrap_personal_context('https://synthetic-0263.example.test','member') member
CROSS JOIN app_data.bootstrap_personal_context('https://synthetic-0263.example.test','owner') owner
CROSS JOIN LATERAL app_private.create_organization_v1(owner.app_user_id,gen_random_uuid(),'0263 rejoined member') organization;

CREATE TEMP TABLE first_invitation_0263 AS
SELECT invitation.*
FROM membership_scope_0263 a
CROSS JOIN LATERAL app_private.create_organization_directed_account_invitation_v1(
  a.owner_id,gen_random_uuid(),a.organization_workspace_id,a.app_user_id
) invitation;

CREATE TEMP TABLE first_membership_0263 AS
SELECT membership.*
FROM membership_scope_0263 a CROSS JOIN first_invitation_0263 i
CROSS JOIN LATERAL app_private.accept_organization_directed_account_invitation_v1(a.app_user_id,i.invitation_id) membership;

CREATE TEMP TABLE leave_0263 AS
SELECT left_org.*
FROM membership_scope_0263 a
CROSS JOIN LATERAL app_private.leave_organization_membership_v1(
  a.app_user_id,a.leave_request_id,a.organization_workspace_id
) left_org;

DO $leave$
BEGIN
  IF NOT EXISTS (SELECT FROM leave_0263 l
    JOIN first_membership_0263 f USING(organization_membership_id)
    JOIN app_data.organization_memberships m USING(organization_membership_id)
    WHERE m.inactive_from_utc=l.effective_at_utc
  ) THEN RAISE EXCEPTION '0263 initial self-leave did not close the original membership'; END IF;
END
$leave$;

-- The join writer timestamps membership at transaction start, while leave
-- uses wall time. Place the genuine prior interval before the second join.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships SET
  active_from_utc=now()-interval '724 hours',inactive_from_utc=now()-interval '723 hours'
WHERE organization_membership_id=(SELECT organization_membership_id FROM leave_0263);
UPDATE app_private.organization_membership_self_leave_request_claims SET effective_at_utc=now()-interval '723 hours'
WHERE request_id=(SELECT leave_request_id FROM membership_scope_0263);
UPDATE app_private.organization_membership_self_leave_audit_events SET effective_at_utc=now()-interval '723 hours'
WHERE request_id=(SELECT leave_request_id FROM membership_scope_0263);
SET LOCAL session_replication_role=origin;

CREATE TEMP TABLE second_invitation_0263 AS
SELECT invitation.*
FROM membership_scope_0263 a
CROSS JOIN LATERAL app_private.create_organization_directed_account_invitation_v1(
  a.owner_id,gen_random_uuid(),a.organization_workspace_id,a.app_user_id
) invitation;

CREATE TEMP TABLE current_membership_0263 AS
SELECT membership.*
FROM membership_scope_0263 a CROSS JOIN second_invitation_0263 i
CROSS JOIN LATERAL app_private.accept_organization_directed_account_invitation_v1(a.app_user_id,i.invitation_id) membership;

UPDATE membership_scope_0263 SET
  former_membership_id=(SELECT organization_membership_id FROM leave_0263),
  current_membership_id=(SELECT organization_membership_id FROM current_membership_0263);

DO $setup$
BEGIN
  IF NOT EXISTS (SELECT FROM membership_scope_0263 a
    JOIN app_data.organization_memberships former ON former.organization_membership_id=a.former_membership_id
    JOIN app_data.organization_memberships current ON current.organization_membership_id=a.current_membership_id
    WHERE current.active_from_utc>=former.inactive_from_utc AND current.inactive_from_utc IS NULL
      AND former.organization_membership_id<>current.organization_membership_id
  ) THEN RAISE EXCEPTION '0263 missing distinct former and current membership'; END IF;
END
$setup$;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM membership_scope_0263;
-- Account expiry also uses the transaction's timestamp. Move the new
-- synthetic membership's start before the deletion request and expiry.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '722 hours'
WHERE organization_membership_id=(SELECT current_membership_id FROM membership_scope_0263);
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM membership_scope_0263);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM membership_scope_0263);
SET LOCAL session_replication_role=origin;

\if :{?seed_0226_rejoined_member}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0263 requires a populated 0226 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0226_rejoined_member AS TABLE membership_scope_0263;
COMMIT;
\quit
\endif
\endif

DO $expiry$
DECLARE
  a record;
  before_former jsonb;
  before_current jsonb;
  before_owner jsonb;
  before_audit jsonb;
  before_claim jsonb;
  saved jsonb;
  completed record;
  replay record;
BEGIN
  SELECT * INTO STRICT a FROM membership_scope_0263;
  SELECT to_jsonb(m) INTO STRICT before_former FROM app_data.organization_memberships m
  WHERE organization_membership_id=a.former_membership_id AND app_user_id=a.app_user_id;
  SELECT to_jsonb(m) INTO STRICT before_current FROM app_data.organization_memberships m
  WHERE organization_membership_id=a.current_membership_id AND app_user_id=a.app_user_id AND inactive_from_utc IS NULL;
  SELECT to_jsonb(m) INTO STRICT before_owner FROM app_data.organization_memberships m
  WHERE organization_membership_id=a.owner_membership_id AND app_user_id=a.owner_id;
  SELECT to_jsonb(e) INTO STRICT before_audit FROM app_private.organization_membership_self_leave_audit_events e
  WHERE request_id=a.leave_request_id AND organization_membership_id=a.former_membership_id
    AND effective_at_utc=(before_former->>'inactive_from_utc')::timestamptz;
  SELECT to_jsonb(c) INTO STRICT before_claim FROM app_private.organization_membership_self_leave_request_claims c
  WHERE request_id=a.leave_request_id AND organization_membership_id=a.former_membership_id AND actor_app_user_id=a.app_user_id
    AND effective_at_utc=(before_former->>'inactive_from_utc')::timestamptz;

  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.workspace_purged_at_utc IS NULL OR completed.memberships_ended_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.organization_workspace_id AND deleted_at IS NULL)
    OR before_former IS DISTINCT FROM (SELECT to_jsonb(m) FROM app_data.organization_memberships m
       WHERE organization_membership_id=a.former_membership_id)
    OR jsonb_set(before_current,'{inactive_from_utc}',to_jsonb(completed.memberships_ended_at_utc))
       IS DISTINCT FROM (SELECT to_jsonb(m) FROM app_data.organization_memberships m
       WHERE organization_membership_id=a.current_membership_id)
    OR before_owner IS DISTINCT FROM (SELECT to_jsonb(m) FROM app_data.organization_memberships m
       WHERE organization_membership_id=a.owner_membership_id)
    OR before_audit IS DISTINCT FROM (SELECT to_jsonb(e) FROM app_private.organization_membership_self_leave_audit_events e
       WHERE request_id=a.leave_request_id)
    OR jsonb_set(before_claim,'{actor_app_user_id}','null'::jsonb)
       IS DISTINCT FROM (SELECT to_jsonb(c) FROM app_private.organization_membership_self_leave_request_claims c
       WHERE request_id=a.leave_request_id)
  THEN RAISE EXCEPTION '0263 expiry changed former history or failed to end current membership'; END IF;

  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0263 exact replay did not preserve the completed state'; END IF;
END
$expiry$;
ROLLBACK;
