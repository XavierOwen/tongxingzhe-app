-- Synthetic contributions after a real leave and rejoin. All changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
CREATE FUNCTION pg_temp.assert_0296(condition boolean,label text) RETURNS void LANGUAGE plpgsql AS $assert$
BEGIN
  IF condition IS DISTINCT FROM true THEN RAISE EXCEPTION '0296 %',label; END IF;
END
$assert$;
CREATE FUNCTION pg_temp.physical_0296() RETURNS jsonb LANGUAGE plpgsql AS $physical$
DECLARE statements text; result jsonb;
BEGIN
  SELECT string_agg(format(
    'SELECT %L::text AS name,coalesce(jsonb_agg(jsonb_build_array(ctid::text,xmin::text,to_jsonb(t)) ORDER BY ctid),''[]''::jsonb) AS rows FROM %I.%I t',
    schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)
  INTO statements FROM pg_tables WHERE schemaname IN ('app_data','app_private');
  EXECUTE 'SELECT jsonb_object_agg(name,rows) FROM ('||statements||') x' INTO result;
  RETURN result;
END
$physical$;


\if :{?check_0226_rejoined_contribution}
CREATE TEMP TABLE fixture_0296_actor AS TABLE public.fixture_0296_actor;
CREATE TEMP TABLE fixture_0296_owner AS TABLE public.fixture_0296_owner;
CREATE TEMP TABLE fixture_0296_org AS TABLE public.fixture_0296_org;
CREATE TEMP TABLE fixture_0296_paths AS TABLE public.fixture_0296_paths;
CREATE TEMP TABLE fixture_0296_cycles AS TABLE public.fixture_0296_cycles;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.physical_0296() IS DISTINCT FROM (SELECT state FROM public.fixture_0296_before)
  THEN RAISE EXCEPTION '0296 upgrade changed real history'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE fixture_0296_actor AS SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0296.example.test','actor');
CREATE TEMP TABLE fixture_0296_owner AS SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0296.example.test','owner');
CREATE TEMP TABLE fixture_0296_empty AS SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0296.example.test','empty');
CREATE TEMP TABLE fixture_0296_org(kind text,organization_workspace_id uuid,project_id uuid,owner_membership_id uuid);
DO $seed$
DECLARE actor uuid := (SELECT app_user_id FROM fixture_0296_actor); owner uuid := (SELECT app_user_id FROM fixture_0296_owner);
  kind text; organization record; invitation uuid; membership uuid; project uuid;
BEGIN
  FOREACH kind IN ARRAY ARRAY['first','second'] LOOP
    SELECT * INTO STRICT organization FROM app_private.create_organization_v1(owner,gen_random_uuid(),'0296 '||kind||' organization');
    INSERT INTO app_data.projects(workspace_id,display_name) VALUES(organization.organization_workspace_id,'0296 '||kind||' project') RETURNING project_id INTO project;
    SELECT invitation_id INTO STRICT invitation FROM app_private.create_organization_directed_account_invitation_v1(owner,gen_random_uuid(),organization.organization_workspace_id,actor);
    SELECT organization_membership_id INTO STRICT membership FROM app_private.accept_organization_directed_account_invitation_v1(actor,invitation);
    IF kind='second' THEN
      PERFORM app_private.assign_organization_project_member_v1(owner,gen_random_uuid(),organization.organization_workspace_id,project,membership);
    END IF;
    PERFORM app_private.assign_organization_project_member_v1(owner,gen_random_uuid(),organization.organization_workspace_id,project,organization.organization_membership_id);
    INSERT INTO fixture_0296_org VALUES(kind,organization.organization_workspace_id,project,organization.organization_membership_id);
  END LOOP;
END
$seed$;
DO $seed$
DECLARE context record; contact text; result record;
BEGIN
  FOR context IN SELECT * FROM fixture_0296_actor UNION ALL SELECT * FROM fixture_0296_owner LOOP
    FOREACH contact IN ARRAY ARRAY['0296-source-one','0296-source-two','0296-unused-source'] LOOP
      contact := contact || CASE WHEN context.app_user_id=(SELECT app_user_id FROM fixture_0296_owner) THEN '-other' ELSE '' END;
      SELECT submitted.* INTO STRICT result FROM app_data.apply_contact_submit_v3(context.app_user_id,contact||'-submit',
        1,'contact.submit.v1','0296-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',context.workspace_id,
          'projectId',context.project_id,'questionnaireVersionId',context.questionnaire_version_id,'reason','0296 retained source',
          'occurredAtUtc','2025-05-06T07:08:09.123456Z','occurredTimeZone','Asia/Shanghai','channel','video_call',
          'location',jsonb_build_object('kind','not_applicable'),'reachCount',2,'interestLevel',3,'answers','[]'::jsonb,'targetLinks','[]'::jsonb)) submitted;
      PERFORM pg_temp.assert_0296(result.result_code='accepted',contact||' submit was rejected');
    END LOOP;
  END LOOP;
END
$seed$;
CREATE TEMP TABLE fixture_0296_paths(label text,preview_id uuid,request_id uuid,copy_id uuid,target_project_id uuid,
  source_contact_id text,membership_id uuid);
CREATE TEMP TABLE fixture_0296_cycles(cycle uuid,leave_request uuid,former uuid,current_member uuid);
DO $history$
DECLARE a record; o record; owner uuid; former uuid; current_member uuid; leave_request uuid:=gen_random_uuid();
  invitation uuid; preview uuid; request uuid; receipt record;
BEGIN
  SELECT * INTO STRICT a FROM fixture_0296_actor;
  SELECT app_user_id INTO STRICT owner FROM fixture_0296_owner;
  SELECT * INTO STRICT o FROM fixture_0296_org WHERE kind='first';
  SELECT organization_membership_id INTO STRICT former FROM app_data.organization_memberships
    WHERE app_user_id=a.app_user_id AND organization_workspace_id=o.organization_workspace_id;
  PERFORM app_private.leave_organization_membership_v1(a.app_user_id,leave_request,o.organization_workspace_id);
  -- Place the first real membership period before the subsequent join.
  SET LOCAL session_replication_role=replica;
  UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '724 hours',inactive_from_utc=now()-interval '723 hours'
    WHERE organization_membership_id=former;
  UPDATE app_private.organization_membership_self_leave_request_claims SET effective_at_utc=now()-interval '723 hours'
    WHERE request_id=leave_request;
  UPDATE app_private.organization_membership_self_leave_audit_events SET effective_at_utc=now()-interval '723 hours'
    WHERE request_id=leave_request;
  SET LOCAL session_replication_role=origin;
  SELECT invitation_id INTO STRICT invitation FROM app_private.create_organization_directed_account_invitation_v1(
    owner,gen_random_uuid(),o.organization_workspace_id,a.app_user_id);
  SELECT organization_membership_id INTO STRICT current_member FROM app_private.accept_organization_directed_account_invitation_v1(
    a.app_user_id,invitation);
  SET LOCAL session_replication_role=replica;
  UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '722 hours' WHERE organization_membership_id=current_member;
  SET LOCAL session_replication_role=origin;
  PERFORM app_private.assign_organization_project_member_v1(owner,gen_random_uuid(),o.organization_workspace_id,o.project_id,current_member);
  SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(
    a.app_user_id,'0296-source-one',o.project_id);
  request:=gen_random_uuid();
  SELECT * INTO STRICT receipt FROM app_private.confirm_personal_history_contribution_v1(a.app_user_id,request,preview);
  INSERT INTO fixture_0296_paths VALUES('current-one',preview,request,receipt.copy_id,o.project_id,'0296-source-one',current_member);
  SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(
    a.app_user_id,'0296-source-two',o.project_id);
  request:=gen_random_uuid();
  SELECT * INTO STRICT receipt FROM app_private.confirm_personal_history_contribution_v1(a.app_user_id,request,preview);
  INSERT INTO fixture_0296_paths VALUES('current-two',preview,request,receipt.copy_id,o.project_id,'0296-source-two',current_member);
  SELECT * INTO STRICT o FROM fixture_0296_org WHERE kind='second';
  SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(
    a.app_user_id,'0296-source-one',o.project_id);
  request:=gen_random_uuid();
  SELECT * INTO STRICT receipt FROM app_private.confirm_personal_history_contribution_v1(a.app_user_id,request,preview);
  INSERT INTO fixture_0296_paths VALUES('other-org',preview,request,receipt.copy_id,o.project_id,'0296-source-one',
    (SELECT organization_membership_id FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id
      AND organization_workspace_id=o.organization_workspace_id));
  INSERT INTO fixture_0296_cycles VALUES(gen_random_uuid(),leave_request,former,current_member);
END
$history$;
-- A new self-leave cannot bypass an existing project membership.
DO $leave_guard$
DECLARE a record; o record; saved jsonb:=pg_temp.physical_0296();
BEGIN
  SELECT * INTO STRICT a FROM fixture_0296_actor;
  SELECT * INTO STRICT o FROM fixture_0296_org WHERE kind='first';
  BEGIN
    PERFORM app_private.leave_organization_membership_v1(a.app_user_id,gen_random_uuid(),o.organization_workspace_id);
    RAISE EXCEPTION '0296 accepted self leave with project membership';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    IF SQLERRM<>'organization membership self-leave forbidden' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.physical_0296() THEN RAISE EXCEPTION '0296 leave refusal changed rows'; END IF;
END
$leave_guard$;
SELECT app_private.request_account_deletion_v1(a.app_user_id,c.cycle) FROM fixture_0296_actor a,fixture_0296_cycles c;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM fixture_0296_actor);
UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=c.effective_at_utc,purge_after_utc=c.purge_after_utc
FROM app_private.account_deletion_current c WHERE claim.request_id=c.deletion_request_id
  AND c.app_user_id=(SELECT app_user_id FROM fixture_0296_actor);
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '722 hours'
WHERE app_user_id=(SELECT app_user_id FROM fixture_0296_actor) AND inactive_from_utc IS NULL;
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '722 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT app_user_id FROM fixture_0296_actor) AND inactive_from_utc IS NULL);
SET LOCAL session_replication_role=origin;
\if :{?seed_0226_rejoined_contribution}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0296 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0296_actor AS TABLE fixture_0296_actor;
CREATE TABLE public.fixture_0296_owner AS TABLE fixture_0296_owner;
CREATE TABLE public.fixture_0296_org AS TABLE fixture_0296_org;
CREATE TABLE public.fixture_0296_paths AS TABLE fixture_0296_paths;
CREATE TABLE public.fixture_0296_cycles AS TABLE fixture_0296_cycles;
CREATE TABLE public.fixture_0296_before AS SELECT pg_temp.physical_0296() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE copies_before_0296 AS TABLE app_private.organization_historical_contact_copies_v1;
CREATE TEMP TABLE members_before_0296 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE claims_before_0296 AS TABLE app_private.organization_membership_self_leave_request_claims;
CREATE TEMP TABLE audits_before_0296 AS TABLE app_private.organization_membership_self_leave_audit_events;
CREATE TEMP TABLE confirmations_before_0296 AS TABLE app_private.personal_history_contribution_confirmations_v1;
DO $intervals$
BEGIN
  IF (SELECT count(*) FROM fixture_0296_paths p
    JOIN app_data.organization_memberships m ON m.organization_membership_id=p.membership_id
    JOIN app_data.project_memberships pm ON pm.organization_membership_id=m.organization_membership_id AND pm.project_id=p.target_project_id
    JOIN app_private.personal_history_contribution_confirmations_v1 c ON c.request_id=p.request_id
    WHERE m.app_user_id=(SELECT app_user_id FROM fixture_0296_actor)
      AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> c.confirmed_at_utc
      AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> c.confirmed_at_utc)<>3
    OR (SELECT count(DISTINCT membership_id) FROM fixture_0296_paths WHERE label IN ('current-one','current-two'))<>1
    OR NOT EXISTS (SELECT FROM fixture_0296_cycles c JOIN app_data.organization_memberships former
      ON former.organization_membership_id=c.former JOIN app_data.organization_memberships current
      ON current.organization_membership_id=c.current_member
      JOIN app_private.organization_membership_self_leave_request_claims claim ON claim.request_id=c.leave_request
      WHERE former.app_user_id=current.app_user_id AND former.organization_workspace_id=current.organization_workspace_id
        AND former.inactive_from_utc=claim.effective_at_utc AND former.inactive_from_utc<current.active_from_utc
        AND claim.organization_membership_id=former.organization_membership_id
        AND current.organization_membership_id<>former.organization_membership_id)
  THEN RAISE EXCEPTION '0296 contribution membership intervals inconsistent'; END IF;
END
$intervals$;
DO $wrong$
DECLARE a uuid:=(SELECT app_user_id FROM fixture_0296_actor); cycle_id uuid:=(SELECT cycle FROM fixture_0296_cycles);
  saved jsonb:=pg_temp.physical_0296();
BEGIN
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE app_private.personal_history_contribution_confirmations_v1
      SET source_contact_id='0296-source-one-other' WHERE request_id=(SELECT request_id FROM fixture_0296_paths WHERE label='current-one');
    SET LOCAL session_replication_role=origin;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a,cycle_id);
    RAISE EXCEPTION '0296 accepted foreign contribution source';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'account history contribution unlink unavailable' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.physical_0296() THEN RAISE EXCEPTION '0296 wrong source changed rows'; END IF;
END
$wrong$;
CREATE FUNCTION pg_temp.fail_0296() RETURNS trigger LANGUAGE plpgsql AS $fail$
BEGIN RAISE EXCEPTION USING ERRCODE='P0296',MESSAGE='0296 late expiry failure'; END
$fail$;
CREATE TRIGGER fail_0296 BEFORE INSERT ON app_private.personal_workspace_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0296();
DO $late$
DECLARE saved jsonb:=pg_temp.physical_0296();
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,c.cycle)
      FROM fixture_0296_actor a,fixture_0296_cycles c;
    RAISE EXCEPTION '0296 missing late fault';
  EXCEPTION WHEN SQLSTATE 'P0296' THEN IF SQLERRM<>'0296 late expiry failure' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.physical_0296() THEN RAISE EXCEPTION '0296 late fault changed rows'; END IF;
END
$late$;
DROP TRIGGER fail_0296 ON app_private.personal_workspace_purge_completions_v1;
CREATE TEMP TABLE completed_0296 AS SELECT r.* FROM fixture_0296_actor a,fixture_0296_cycles c,
LATERAL app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,c.cycle) r;
DO $expiry$
DECLARE a record; c record; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM fixture_0296_actor;
  SELECT * INTO STRICT c FROM fixture_0296_cycles;
  IF EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN members_before_0296 old USING(organization_membership_id)
      WHERE m.organization_membership_id=c.former AND m.app_user_id=a.app_user_id AND to_jsonb(m)=to_jsonb(old))
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN completed_0296 r ON m.inactive_from_utc=r.memberships_ended_at_utc
      WHERE m.organization_membership_id=c.current_member AND m.app_user_id=a.app_user_id)
    OR EXISTS (TABLE copies_before_0296 EXCEPT TABLE app_private.organization_historical_contact_copies_v1)
    OR EXISTS (SELECT FROM confirmations_before_0296 old JOIN app_private.personal_history_contribution_confirmations_v1 current USING(request_id)
      WHERE to_jsonb(current) IS DISTINCT FROM CASE WHEN old.actor_app_user_id=a.app_user_id
        THEN to_jsonb(old)||jsonb_build_object('actor_app_user_id',NULL,'source_contact_id',NULL) ELSE to_jsonb(old) END)
    OR EXISTS (SELECT FROM claims_before_0296 old JOIN app_private.organization_membership_self_leave_request_claims current USING(request_id)
      WHERE to_jsonb(current) IS DISTINCT FROM CASE WHEN old.request_id=c.leave_request
        THEN to_jsonb(old)||jsonb_build_object('actor_app_user_id',NULL) ELSE to_jsonb(old) END)
    OR EXISTS (TABLE audits_before_0296 EXCEPT TABLE app_private.organization_membership_self_leave_audit_events)
  THEN RAISE EXCEPTION '0296 expiry changed shared history'; END IF;
  saved:=pg_temp.physical_0296();
  IF EXISTS (SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,c.cycle) EXCEPT TABLE completed_0296)
    OR saved IS DISTINCT FROM pg_temp.physical_0296()
  THEN RAISE EXCEPTION '0296 expiry replay changed rows'; END IF;
END
$expiry$;

-- Terminate the first organization independently. The second keeps its copy.
CREATE TEMP TABLE org_cycle_0296 AS SELECT r.* FROM fixture_0296_owner owner,fixture_0296_org o,
LATERAL app_private.request_organization_deletion_v1(owner.app_user_id,gen_random_uuid(),o.organization_workspace_id) r
WHERE o.kind='first';
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current SET effective_at_utc=transaction_timestamp()-interval '721 hours',
  purge_after_utc=transaction_timestamp()-interval '1 hour'
WHERE organization_workspace_id=(SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='first');
UPDATE app_private.organization_deletion_request_claims claim SET effective_at_utc=attempt.effective_at_utc,purge_after_utc=attempt.purge_after_utc
FROM app_private.organization_deletion_current attempt WHERE claim.request_id=attempt.deletion_request_id
  AND attempt.organization_workspace_id=(SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='first');
UPDATE app_private.organization_deletion_audit_events audit SET occurred_at_utc=attempt.effective_at_utc
FROM app_private.organization_deletion_current attempt WHERE audit.request_id=attempt.deletion_request_id
  AND attempt.organization_workspace_id=(SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='first');
UPDATE app_data.workspaces workspace SET deleted_at=attempt.effective_at_utc FROM app_private.organization_deletion_current attempt
WHERE workspace.workspace_id=attempt.organization_workspace_id AND workspace.workspace_id=(
  SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='first');
SET LOCAL session_replication_role=origin;
SELECT * FROM app_private.finalize_organization_purge_v1(
  (SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='first'),(SELECT deletion_request_id FROM org_cycle_0296));
DO $purged$
DECLARE saved jsonb:=pg_temp.physical_0296();
BEGIN
  IF EXISTS (SELECT FROM app_private.organization_historical_contact_copies_v1
      WHERE target_project_id=(SELECT project_id FROM fixture_0296_org WHERE kind='first'))
    OR EXISTS (SELECT FROM app_private.personal_history_contribution_confirmations_v1
      WHERE target_project_id=(SELECT project_id FROM fixture_0296_org WHERE kind='first'))
    OR NOT EXISTS (SELECT FROM copies_before_0296 old JOIN app_private.organization_historical_contact_copies_v1 current USING(copy_id)
      WHERE old.copy_id=(SELECT copy_id FROM fixture_0296_paths WHERE label='other-org') AND to_jsonb(old)=to_jsonb(current))
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=(SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='second')
      AND deleted_at IS NULL)
  THEN RAISE EXCEPTION '0296 independent organization purge differs'; END IF;
  PERFORM app_private.finalize_organization_purge_v1(
    (SELECT organization_workspace_id FROM fixture_0296_org WHERE kind='first'),(SELECT deletion_request_id FROM org_cycle_0296));
  IF saved IS DISTINCT FROM pg_temp.physical_0296() THEN RAISE EXCEPTION '0296 organization replay changed rows'; END IF;
END
$purged$;
ROLLBACK;
