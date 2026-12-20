-- Synthetic confirmed and stale personal contribution histories. All changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
CREATE FUNCTION pg_temp.assert_0293(condition boolean,label text) RETURNS void LANGUAGE plpgsql AS $assert$
BEGIN
  IF condition IS DISTINCT FROM true THEN RAISE EXCEPTION '0293 %',label; END IF;
END
$assert$;
CREATE FUNCTION pg_temp.physical_0293() RETURNS jsonb LANGUAGE plpgsql AS $physical$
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

\if :{?check_0226_contribution_lifecycle}
CREATE TEMP TABLE fixture_0293_actor AS TABLE public.fixture_0293_actor;
CREATE TEMP TABLE fixture_0293_owner AS TABLE public.fixture_0293_owner;
CREATE TEMP TABLE fixture_0293_org AS TABLE public.fixture_0293_org;
CREATE TEMP TABLE fixture_0293_paths AS TABLE public.fixture_0293_paths;
CREATE TEMP TABLE fixture_0293_cycle AS TABLE public.fixture_0293_cycle;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.physical_0293() IS DISTINCT FROM (SELECT state FROM public.fixture_0293_before)
  THEN RAISE EXCEPTION '0293 upgrade changed real history'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE fixture_0293_actor AS SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0293.example.test','actor');
CREATE TEMP TABLE fixture_0293_owner AS SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0293.example.test','owner');
CREATE TEMP TABLE fixture_0293_empty AS SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0293.example.test','empty');
CREATE TEMP TABLE fixture_0293_org(kind text,organization_workspace_id uuid,project_id uuid,owner_membership_id uuid);
DO $seed$
DECLARE actor uuid := (SELECT app_user_id FROM fixture_0293_actor); owner uuid := (SELECT app_user_id FROM fixture_0293_owner);
  kind text; organization record; invitation uuid; membership uuid; project uuid;
BEGIN
  FOREACH kind IN ARRAY ARRAY['first','second'] LOOP
    SELECT * INTO STRICT organization FROM app_private.create_organization_v1(owner,gen_random_uuid(),'0293 '||kind||' organization');
    INSERT INTO app_data.projects(workspace_id,display_name) VALUES(organization.organization_workspace_id,'0293 '||kind||' project') RETURNING project_id INTO project;
    SELECT invitation_id INTO STRICT invitation FROM app_private.create_organization_directed_account_invitation_v1(owner,gen_random_uuid(),organization.organization_workspace_id,actor);
    SELECT organization_membership_id INTO STRICT membership FROM app_private.accept_organization_directed_account_invitation_v1(actor,invitation);
    PERFORM app_private.assign_organization_project_member_v1(owner,gen_random_uuid(),organization.organization_workspace_id,project,membership);
    PERFORM app_private.assign_organization_project_member_v1(owner,gen_random_uuid(),organization.organization_workspace_id,project,organization.organization_membership_id);
    INSERT INTO fixture_0293_org VALUES(kind,organization.organization_workspace_id,project,organization.organization_membership_id);
  END LOOP;
END
$seed$;
DO $seed$
DECLARE context record; contact text; result record;
BEGIN
  FOR context IN SELECT * FROM fixture_0293_actor UNION ALL SELECT * FROM fixture_0293_owner LOOP
    FOREACH contact IN ARRAY ARRAY['0293-source-one','0293-source-two','0293-unused-source'] LOOP
      contact := contact || CASE WHEN context.app_user_id=(SELECT app_user_id FROM fixture_0293_owner) THEN '-other' ELSE '' END;
      SELECT submitted.* INTO STRICT result FROM app_data.apply_contact_submit_v3(context.app_user_id,contact||'-submit',
        1,'contact.submit.v1','0293-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',context.workspace_id,
          'projectId',context.project_id,'questionnaireVersionId',context.questionnaire_version_id,'reason','0293 retained source',
          'occurredAtUtc','2025-05-06T07:08:09.123456Z','occurredTimeZone','Asia/Shanghai','channel','video_call',
          'location',jsonb_build_object('kind','not_applicable'),'reachCount',2,'interestLevel',3,'answers','[]'::jsonb,'targetLinks','[]'::jsonb)) submitted;
      PERFORM pg_temp.assert_0293(result.result_code='accepted',contact||' submit was rejected');
    END LOOP;
  END LOOP;
END
$seed$;
CREATE TEMP TABLE fixture_0293_paths(kind text,preview_id uuid,request_id uuid,copy_id uuid,target_project_id uuid,source_contact_id text);
DO $seed$
DECLARE actor uuid := (SELECT app_user_id FROM fixture_0293_actor); owner uuid := (SELECT app_user_id FROM fixture_0293_owner);
  org record; source text; preview uuid; request uuid; receipt record;
BEGIN
  FOR org IN TABLE fixture_0293_org LOOP
    FOREACH source IN ARRAY ARRAY['0293-source-one','0293-source-two'] LOOP
      SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(actor,source,org.project_id);
      request := gen_random_uuid();
      SELECT * INTO STRICT receipt FROM app_private.confirm_personal_history_contribution_v1(actor,request,preview);
      INSERT INTO fixture_0293_paths VALUES(org.kind||'-'||source,preview,request,receipt.copy_id,org.project_id,source);
    END LOOP;
    SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(actor,'0293-unused-source',org.project_id);
    INSERT INTO fixture_0293_paths VALUES(org.kind||'-unused',preview,NULL,NULL,org.project_id,'0293-unused-source');
  END LOOP;
  SELECT project_id INTO STRICT org FROM fixture_0293_org WHERE kind='first';
  SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(owner,'0293-source-one-other',org.project_id);
  request := gen_random_uuid();
  SELECT * INTO STRICT receipt FROM app_private.confirm_personal_history_contribution_v1(owner,request,preview);
  INSERT INTO fixture_0293_paths VALUES('other-actor',preview,request,receipt.copy_id,org.project_id,'0293-source-one-other');
END
$seed$;

-- Change both a confirmed source and a preview-only source through the actual writer.
DO $void$
DECLARE actor record; source record; response record;
BEGIN
  SELECT * INTO STRICT actor FROM fixture_0293_actor;
  FOR source IN SELECT * FROM app_data.contacts WHERE app_user_id=actor.app_user_id
    AND contact_id IN ('0293-source-one','0293-unused-source') LOOP
    SELECT * INTO STRICT response FROM app_data.apply_contact_void_v3(actor.app_user_id,source.contact_id||'-void',1,
      'contact.void.v1','0293-device',source.contact_id,source.current_revision,
      jsonb_build_object('contactId',source.contact_id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
        'reason','0293 source withdrawn'));
    IF response.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0293 void failed: %',response; END IF;
  END LOOP;
  IF (SELECT count(*) FROM app_data.contacts WHERE app_user_id=actor.app_user_id AND lifecycle_status='voided'
      AND contact_id IN ('0293-source-one','0293-unused-source'))<>2
  THEN RAISE EXCEPTION '0293 missing voided sources'; END IF;
END
$void$;
-- Replay before expiry remains bound to the original copy after source withdrawal.
-- An unconfirmed preview of a withdrawn source cannot create a copy.
DO $replay$
DECLARE a record; p record; response record; saved jsonb:=pg_temp.physical_0293();
BEGIN
  SELECT * INTO STRICT a FROM fixture_0293_actor;
  SELECT * INTO STRICT p FROM fixture_0293_paths WHERE kind='first-0293-source-one';
  SELECT * INTO STRICT response FROM app_private.confirm_personal_history_contribution_v1(a.app_user_id,p.request_id,p.preview_id);
  IF response.copy_id IS DISTINCT FROM p.copy_id THEN RAISE EXCEPTION '0293 confirmed replay changed'; END IF;
  SELECT * INTO STRICT p FROM fixture_0293_paths WHERE kind='first-unused';
  BEGIN
    PERFORM app_private.confirm_personal_history_contribution_v1(a.app_user_id,gen_random_uuid(),p.preview_id);
    RAISE EXCEPTION '0293 stale preview accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    IF SQLERRM<>'personal history contribution idempotency conflict' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.physical_0293() THEN RAISE EXCEPTION '0293 replay changed rows'; END IF;
END
$replay$;

CREATE TEMP TABLE fixture_0293_cycle AS SELECT receipt.* FROM fixture_0293_actor actor,
  LATERAL app_private.request_account_deletion_v1(actor.app_user_id,gen_random_uuid()) receipt;
-- Synthetic deadline and membership interval; the normal writer supplied every claim.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM fixture_0293_actor);
UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=c.effective_at_utc,purge_after_utc=c.purge_after_utc
FROM app_private.account_deletion_current c WHERE claim.request_id=c.deletion_request_id
  AND c.app_user_id=(SELECT app_user_id FROM fixture_0293_actor);
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '721 hours'
WHERE app_user_id=(SELECT app_user_id FROM fixture_0293_actor);
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '721 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT app_user_id FROM fixture_0293_actor));
SET LOCAL session_replication_role=origin;
\if :{?seed_0226_contribution_lifecycle}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0293 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0293_actor AS TABLE fixture_0293_actor;
CREATE TABLE public.fixture_0293_owner AS TABLE fixture_0293_owner;
CREATE TABLE public.fixture_0293_org AS TABLE fixture_0293_org;
CREATE TABLE public.fixture_0293_paths AS TABLE fixture_0293_paths;
CREATE TABLE public.fixture_0293_cycle AS TABLE fixture_0293_cycle;
CREATE TABLE public.fixture_0293_before AS SELECT pg_temp.physical_0293() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE copies_before_0293 AS TABLE app_private.organization_historical_contact_copies_v1;
CREATE TEMP TABLE other_previews_0293 AS SELECT * FROM app_private.personal_history_contribution_previews_v1
WHERE actor_app_user_id=(SELECT app_user_id FROM fixture_0293_owner);
CREATE TEMP TABLE other_confirmations_0293 AS SELECT * FROM app_private.personal_history_contribution_confirmations_v1
WHERE actor_app_user_id=(SELECT app_user_id FROM fixture_0293_owner);
CREATE TEMP TABLE previews_before_0293 AS TABLE app_private.personal_history_contribution_previews_v1;
CREATE TEMP TABLE confirmations_before_0293 AS TABLE app_private.personal_history_contribution_confirmations_v1;

DO $failures$
DECLARE a record; p record; saved jsonb:=pg_temp.physical_0293();
BEGIN
  SELECT * INTO STRICT a FROM fixture_0293_actor;
  SELECT * INTO STRICT p FROM fixture_0293_paths WHERE kind='first-0293-source-one';
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE app_private.personal_history_contribution_previews_v1
    SET source_contact_id='0293-source-one-other' WHERE preview_id=p.preview_id;
    SET LOCAL session_replication_role=origin;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,
      (SELECT deletion_request_id FROM fixture_0293_cycle));
    RAISE EXCEPTION '0293 accepted wrong source';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'account history contribution unlink unavailable' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.physical_0293() THEN RAISE EXCEPTION '0293 source refusal changed rows'; END IF;
END
$failures$;

CREATE FUNCTION pg_temp.fail_0293_completion() RETURNS trigger LANGUAGE plpgsql AS $fail$
BEGIN
  RAISE EXCEPTION USING ERRCODE='P0293',MESSAGE='0293 late workspace completion failure';
END
$fail$;
CREATE TRIGGER fixture_0293_failure BEFORE INSERT ON app_private.personal_workspace_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0293_completion();
DO $late$
DECLARE a record; saved jsonb:=pg_temp.physical_0293();
BEGIN
  SELECT * INTO STRICT a FROM fixture_0293_actor;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,
      (SELECT deletion_request_id FROM fixture_0293_cycle));
    RAISE EXCEPTION '0293 missing late failure';
  EXCEPTION WHEN SQLSTATE 'P0293' THEN
    IF SQLERRM<>'0293 late workspace completion failure' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.physical_0293() THEN RAISE EXCEPTION '0293 late failure changed rows'; END IF;
END
$late$;
DROP TRIGGER fixture_0293_failure ON app_private.personal_workspace_purge_completions_v1;

CREATE TEMP TABLE completion_0293 AS SELECT r.* FROM fixture_0293_actor a,fixture_0293_cycle c,
LATERAL app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,c.deletion_request_id) r;
DO $completed$
DECLARE a record; saved jsonb:=pg_temp.physical_0293();
BEGIN
  SELECT * INTO STRICT a FROM fixture_0293_actor;
  IF EXISTS (SELECT FROM app_data.contacts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=a.app_user_id)
    OR EXISTS (SELECT * FROM copies_before_0293 EXCEPT SELECT * FROM app_private.organization_historical_contact_copies_v1)
    OR EXISTS (SELECT * FROM other_previews_0293 EXCEPT SELECT * FROM app_private.personal_history_contribution_previews_v1)
    OR EXISTS (SELECT * FROM other_confirmations_0293 EXCEPT SELECT * FROM app_private.personal_history_contribution_confirmations_v1)
    OR EXISTS (SELECT FROM previews_before_0293 old JOIN app_private.personal_history_contribution_previews_v1 p USING(preview_id)
      WHERE to_jsonb(p) IS DISTINCT FROM CASE WHEN old.actor_app_user_id=a.app_user_id
        THEN to_jsonb(old)||jsonb_build_object('actor_app_user_id',NULL,'source_contact_id',NULL) ELSE to_jsonb(old) END)
    OR (SELECT count(*) FROM previews_before_0293)<>(SELECT count(*) FROM app_private.personal_history_contribution_previews_v1)
    OR EXISTS (SELECT FROM confirmations_before_0293 old JOIN app_private.personal_history_contribution_confirmations_v1 p USING(request_id)
      WHERE to_jsonb(p) IS DISTINCT FROM CASE WHEN old.actor_app_user_id=a.app_user_id
        THEN to_jsonb(old)||jsonb_build_object('actor_app_user_id',NULL,'source_contact_id',NULL) ELSE to_jsonb(old) END)
    OR (SELECT count(*) FROM confirmations_before_0293)<>(SELECT count(*) FROM app_private.personal_history_contribution_confirmations_v1)
  THEN RAISE EXCEPTION '0293 retained contribution or scope changed'; END IF;
  IF EXISTS (SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,
       (SELECT deletion_request_id FROM fixture_0293_cycle)) EXCEPT TABLE completion_0293)
    OR saved IS DISTINCT FROM pg_temp.physical_0293()
  THEN RAISE EXCEPTION '0293 expiry replay changed rows'; END IF;
END
$completed$;
ROLLBACK;
