-- Synthetic PG16 only. Linked personal merge contacts are real 0134 sources.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\if :{?check_0226_linked_contribution}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0308_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0308_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0308_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0308_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0308_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0308_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0308_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0308_evidence;
CREATE TEMP TABLE cycles_0304 AS TABLE public.fixture_0308_cycles;
CREATE TEMP TABLE contribution_0308 AS TABLE public.fixture_0308_contribution;
DO $upgrade$
BEGIN
 IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
 OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0308_before)
 THEN RAISE EXCEPTION '0308 upgrade changed original history'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
CREATE TEMP TABLE contribution_0308(org uuid,project uuid,actor uuid,owner uuid,source text,preview uuid,request uuid,copy uuid);
DO $contribute$
DECLARE a record; b record; org record; invitation uuid; membership uuid; project uuid; preview uuid; request uuid:=gen_random_uuid(); receipt record;
BEGIN
 SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
 SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
 IF NOT EXISTS (SELECT FROM app_data.contacts c JOIN app_data.contact_target_links l USING(contact_id)
   WHERE c.contact_id='0280-due-known' AND c.app_user_id=a.app_user_id)
 THEN RAISE EXCEPTION '0308 missing linked source'; END IF;
 SELECT * INTO STRICT org FROM app_private.create_organization_v1(b.app_user_id,gen_random_uuid(),'0308 organization');
 INSERT INTO app_data.projects(workspace_id,display_name) VALUES(org.organization_workspace_id,'0308 project') RETURNING project_id INTO project;
 SELECT invitation_id INTO STRICT invitation FROM app_private.create_organization_directed_account_invitation_v1(b.app_user_id,gen_random_uuid(),org.organization_workspace_id,a.app_user_id);
 SELECT organization_membership_id INTO STRICT membership FROM app_private.accept_organization_directed_account_invitation_v1(a.app_user_id,invitation);
 PERFORM app_private.assign_organization_project_member_v1(b.app_user_id,gen_random_uuid(),org.organization_workspace_id,project,membership);
 SELECT preview_id INTO STRICT preview FROM app_private.preview_personal_history_contribution_v1(a.app_user_id,'0280-due-known',project);
 SELECT * INTO STRICT receipt FROM app_private.confirm_personal_history_contribution_v1(a.app_user_id,request,preview);
 INSERT INTO contribution_0308 VALUES(org.organization_workspace_id,project,a.app_user_id,b.app_user_id,'0280-due-known',preview,request,receipt.copy_id);
END
$contribute$;
\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql
\ir shared/recovered_dispatch_seed_0304.sql
\if :{?seed_0226_linked_contribution}
DO $prior$
BEGIN
 IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
 THEN RAISE EXCEPTION '0308 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0308_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0308_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0308_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0308_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0308_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0308_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0308_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0308_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0308_cycles AS TABLE cycles_0304;
CREATE TABLE public.fixture_0308_contribution AS TABLE contribution_0308;
CREATE TABLE public.fixture_0308_before AS SELECT pg_temp.fixture_database_state() state;
COMMIT;
\quit
\endif
\endif

\if :{?check_0226_linked_contribution}
\ir shared/mixed_reuse_observations_0290.sql
\endif
CREATE TEMP TABLE before_0308 AS SELECT pg_temp.fixture_database_state() state,pg_temp.row_versions_0290() versions;
SAVEPOINT candidate_0308;
\ir shared/terminal_merge_sources_0280.sql
\set combined_personal_0285 true
\ir shared/terminal_merge_clearance_0280.sql
\unset combined_personal_0285
\ir shared/reconciled_dispatch_clearance_0301.sql
DO $expiry$
DECLARE c record; a record; original record; replay record; copy_before jsonb; completed record;
BEGIN
 SELECT * INTO STRICT c FROM contribution_0308;
 SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
 IF NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id=c.source AND app_user_id=c.actor)
 OR NOT EXISTS (SELECT FROM app_private.personal_history_contribution_confirmations_v1 WHERE request_id=c.request AND source_contact_id=c.source)
 THEN RAISE EXCEPTION '0308 missing original source'; END IF;
 SELECT to_jsonb(t) INTO STRICT copy_before FROM app_private.organization_historical_contact_copies_v1 t WHERE copy_id=c.copy;
 -- The recovered cycle is already pending. Advance only its synthetic deadline.
 SET LOCAL session_replication_role=replica;
 UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
 WHERE app_user_id=c.actor;
 UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=cur.effective_at_utc,purge_after_utc=cur.purge_after_utc
 FROM app_private.account_deletion_current cur WHERE cur.app_user_id=c.actor AND claim.request_id=cur.deletion_request_id;
 UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '722 hours'
 WHERE app_user_id=c.actor AND inactive_from_utc IS NULL;
 UPDATE app_data.project_memberships SET active_from_utc=now()-interval '722 hours'
 WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
 WHERE app_user_id=c.actor) AND inactive_from_utc IS NULL;
 SET LOCAL session_replication_role=origin;
 SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(c.actor,
   (SELECT deletion_request_id FROM app_private.account_deletion_current WHERE app_user_id=c.actor));
 IF EXISTS (SELECT FROM app_data.contacts WHERE contact_id=c.source)
 OR NOT EXISTS (SELECT FROM app_private.personal_history_contribution_confirmations_v1
 WHERE request_id=c.request AND actor_app_user_id IS NULL AND source_contact_id IS NULL AND copy_id=c.copy)
 OR NOT EXISTS (SELECT FROM app_private.personal_history_contribution_previews_v1
 WHERE preview_id=c.preview AND actor_app_user_id IS NULL AND source_contact_id IS NULL)
 OR copy_before IS DISTINCT FROM (SELECT to_jsonb(t) FROM app_private.organization_historical_contact_copies_v1 t WHERE copy_id=c.copy)
 THEN RAISE EXCEPTION '0308 contribution source unlink or copy changed'; END IF;
END
$expiry$;
-- The surviving owner can independently finalize the organization.
DO $organization$
DECLARE c record; cycle record; saved jsonb; versions jsonb; first_result record; replay record;
BEGIN
 SELECT * INTO STRICT c FROM contribution_0308;
 SELECT * INTO STRICT cycle FROM app_private.request_organization_deletion_v1(c.owner,gen_random_uuid(),c.org);
 SET LOCAL session_replication_role=replica;
 UPDATE app_private.organization_deletion_current SET effective_at_utc=now()-interval '721 hours',purge_after_utc=now()-interval '1 hour' WHERE organization_workspace_id=c.org;
 UPDATE app_private.organization_deletion_request_claims claim SET effective_at_utc=cur.effective_at_utc,purge_after_utc=cur.purge_after_utc
 FROM app_private.organization_deletion_current cur WHERE cur.organization_workspace_id=c.org AND claim.request_id=cur.deletion_request_id;
 UPDATE app_private.organization_deletion_audit_events audit SET occurred_at_utc=cur.effective_at_utc
 FROM app_private.organization_deletion_current cur WHERE cur.organization_workspace_id=c.org AND audit.request_id=cur.deletion_request_id;
 UPDATE app_data.workspaces w SET deleted_at=cur.effective_at_utc FROM app_private.organization_deletion_current cur
 WHERE w.workspace_id=c.org AND cur.organization_workspace_id=c.org;
 SET LOCAL session_replication_role=origin;
 SELECT * INTO STRICT first_result FROM app_private.finalize_organization_purge_v1(c.org,cycle.deletion_request_id);
 IF first_result.purge_completed_at_utc IS NULL
 OR EXISTS (SELECT FROM app_private.organization_historical_contact_copies_v1 WHERE copy_id=c.copy)
 OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=c.owner AND status='active')
 THEN RAISE EXCEPTION '0308 independent organization did not finalize'; END IF;
 saved:=pg_temp.fixture_database_state(); versions:=pg_temp.row_versions_0290();
 SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(c.org,cycle.deletion_request_id);
 IF replay IS DISTINCT FROM first_result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
 OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
 THEN RAISE EXCEPTION '0308 organization replay wrote data'; END IF;
END
$organization$;
ROLLBACK TO candidate_0308;
DO $rollback$
BEGIN
 IF (SELECT state FROM before_0308) IS DISTINCT FROM pg_temp.fixture_database_state()
 OR (SELECT versions FROM before_0308) IS DISTINCT FROM pg_temp.row_versions_0290()
 OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
 THEN RAISE EXCEPTION '0308 failed to restore state or structure'; END IF;
END
$rollback$;
ROLLBACK;
