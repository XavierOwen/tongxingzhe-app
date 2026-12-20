-- The synthetic contact inputs are submission facts and explicitly
-- independent editor revisions. No accepted command or conflict chain is
-- inferred from their IDs. Those cases have separate 0241–0271 proofs.
ALTER TABLE app_data.contacts ADD UNIQUE(contact_id,workspace_id,project_id,deleted_author_key);
ALTER TABLE app_data.contact_revisions ADD COLUMN deleted_editor_key uuid,
  ALTER COLUMN revised_by_app_user_id DROP NOT NULL, ADD CHECK (num_nonnulls(revised_by_app_user_id,deleted_editor_key)=1);
ALTER TABLE app_data.change_feed ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL, ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD CONSTRAINT feed_0281 FOREIGN KEY(aggregate_id,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key) DEFERRABLE;

CREATE TEMP TABLE before_0281 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE history_before_0275 AS TABLE history_0275;
CREATE TEMP TABLE followup_before_0281 AS TABLE followup_rows_0277;
CREATE TEMP TABLE members_before_0281 AS TABLE app_data.organization_memberships;

-- Independent candidates cannot simply be run one after the other.
-- Report retirement removes the member prerequisite for follow-up, while
-- the original contact candidate independently samples a different key.
\if :{?atomic_account_0288}
\else
DO $separate$
DECLARE a record; saved jsonb:=(SELECT state FROM before_0281);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  BEGIN
    IF pg_temp.unlink_report_roles_0276(a.app_user_id,a.cycle)<>76
      OR pg_temp.unlink_author_0232(a.app_user_id)<>30
    THEN RAISE EXCEPTION '0281 original independent candidates missing evidence'; END IF;
    IF NOT EXISTS (SELECT FROM app_data.contacts c JOIN app_data.organization_memberships m ON m.organization_workspace_id=c.workspace_id
      WHERE c.deleted_author_key IS NOT NULL AND m.deleted_author_key IS NOT NULL
        AND c.deleted_author_key IS DISTINCT FROM m.deleted_author_key)
    THEN RAISE EXCEPTION '0281 separate key generation did not exhibit the mismatch'; END IF;
    PERFORM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0281 independently retired member still satisfied the follow-up prerequisite';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'0277 inconsistent follow-up source' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE changes_0275)
    OR EXISTS(TABLE keys_0277) OR EXISTS(TABLE changes_0277)
  THEN RAISE EXCEPTION '0281 separate candidate rejection changed data'; END IF;
END
$separate$;
\endif

CREATE TEMP TABLE keys_0281(actor_id uuid,workspace_id uuid,author_key uuid NOT NULL UNIQUE,
  PRIMARY KEY(actor_id,workspace_id)) ON COMMIT DROP;

-- Retain both original candidate bodies and source checks. The follow-up
-- phase uses the common mapping but leaves the member intact for the report
-- phase's authorization checks. The report phase consumes the same mapping
-- and performs the single member-history transition.
DO $map$
DECLARE report_definition text:=pg_get_functiondef('pg_temp.unlink_legacy_publisher_0275(uuid,uuid)'::regprocedure);
  followup_definition text:=pg_get_functiondef('pg_temp.unlink_followup_0277(uuid,uuid)'::regprocedure);
  report_anchor constant text:=$report$SELECT organization_workspace_id,gen_random_uuid() AS author_key
    FROM app_data.organization_memberships WHERE app_user_id=actor GROUP BY organization_workspace_id$report$;
  followup_anchor constant text:=$followup$  INSERT INTO keys_0277 SELECT organization_workspace_id,gen_random_uuid()
  FROM app_data.organization_memberships WHERE app_user_id=actor GROUP BY organization_workspace_id;
  INSERT INTO changes_0277
  SELECT m.tableoid,jsonb_build_object('organization_membership_id',m.organization_membership_id),to_jsonb(m),
    to_jsonb(m)||jsonb_build_object('app_user_id',NULL,'deleted_author_key',k.author_key),k.author_key
  FROM app_data.organization_memberships m JOIN keys_0277 k ON k.workspace_id=m.organization_workspace_id WHERE m.app_user_id=actor;$followup$;
BEGIN
  IF length(report_definition)-length(replace(report_definition,report_anchor,''))<>length(report_anchor)
    OR length(followup_definition)-length(replace(followup_definition,followup_anchor,''))<>length(followup_anchor)
  THEN RAISE EXCEPTION '0281 candidate mapping anchors changed'; END IF;
  EXECUTE replace(report_definition,report_anchor,
    'SELECT workspace_id AS organization_workspace_id,author_key FROM pg_temp.keys_0281 WHERE actor_id=actor');
  EXECUTE replace(followup_definition,followup_anchor,
    '  INSERT INTO keys_0277 SELECT workspace_id,author_key FROM pg_temp.keys_0281 WHERE actor_id=actor;');
END
$map$;

CREATE TEMP VIEW contact_roles_0281 AS
SELECT 'author'::text AS role,c.tableoid AS relation_id,jsonb_build_object('contact_id',c.contact_id) AS row_key,
  c.workspace_id,c.project_id,c.app_user_id AS actor_id,c.deleted_author_key AS deleted_key,c.first_submitted_at_utc AS event_time,
  to_jsonb(c) AS document,c.ctid AS row_version
FROM app_data.contacts c
UNION ALL SELECT 'editor',v.tableoid,jsonb_build_object('contact_id',v.contact_id,'revision_number',v.revision_number),
  c.workspace_id,c.project_id,v.revised_by_app_user_id,v.deleted_editor_key,v.revised_at_utc,to_jsonb(v),v.ctid
FROM app_data.contact_revisions v LEFT JOIN app_data.contacts c USING(contact_id)
UNION ALL SELECT 'feed',f.tableoid,jsonb_build_object('cursor_token',f.cursor_token),f.workspace_id,f.project_id,f.app_user_id,
  f.deleted_author_key,f.created_at_utc,to_jsonb(f),f.ctid
FROM app_data.change_feed f;
CREATE TEMP TABLE contact_before_0281 AS TABLE contact_roles_0281;

-- These synthetic organization follow-up facts have business timestamps but
-- no independent organization follow-up capability record.
CREATE TEMP VIEW followup_periods_0281 AS
SELECT r.*,(CASE
  WHEN r.relation_id='app_data.promotion_target_assignments'::regclass THEN r.document->>'assigned_at'
  WHEN r.relation_id='app_data.promotion_target_project_relationships'::regclass AND r.actor_column='established_by_app_user_id'
    THEN r.document->>'established_at'
  WHEN r.actor_column='resolved_by_app_user_id' THEN r.document->>'resolved_at'
  WHEN r.actor_column='changed_by_app_user_id' THEN r.document->>'changed_at'
  WHEN r.actor_column='updated_by_app_user_id' THEN r.document->>'updated_at'
  WHEN r.actor_column IN ('created_by_app_user_id','actor_app_user_id') AND r.document ? 'created_at'
    THEN r.document->>'created_at'
  ELSE r.document->>'occurred_at'
END)::timestamptz AS role_at
FROM role_rows_0277 r;

CREATE TEMP VIEW organization_roles_0281 AS
SELECT 'contact'::text AS family,role,relation_id,row_key,workspace_id,actor_id,deleted_key FROM contact_roles_0281
UNION ALL SELECT 'followup',actor_column,relation_id,row_key,workspace_id,actor_id,deleted_key FROM role_rows_0277
UNION ALL SELECT 'report',kind,relation_id,jsonb_build_object('row_id',row_id),workspace_id,actor_id,deleted_author_key FROM history_0275
UNION ALL SELECT 'membership','member',m.tableoid,jsonb_build_object('organization_membership_id',m.organization_membership_id),
  m.organization_workspace_id,m.app_user_id,m.deleted_author_key FROM app_data.organization_memberships m;

CREATE TEMP TABLE affected_roles_0281(family text,role text,relation_id oid,row_key jsonb,workspace_id uuid,
  PRIMARY KEY(family,role,relation_id,row_key)) ON COMMIT DROP;

-- Exact contact, editor and initial-feed identity-only changes share the
-- currently authorized transaction mapping. A different actor's editor is
-- an independent role and is never rewritten as the original author's key.
CREATE FUNCTION pg_temp.guard_contact_identity_0281() RETURNS trigger LANGUAGE plpgsql AS $guard$
DECLARE old_doc jsonb:=to_jsonb(OLD); new_doc jsonb:=to_jsonb(NEW); organization uuid; original_actor uuid;
BEGIN
  organization:=(old_doc->>'workspace_id')::uuid;
  IF TG_RELID='app_data.contact_revisions'::regclass THEN
    SELECT workspace_id INTO STRICT organization FROM app_data.contacts c WHERE c.contact_id=OLD.contact_id;
  END IF;
  original_actor:=(old_doc->>TG_ARGV[0])::uuid;
  IF original_actor IS NOT NULL AND old_doc->>TG_ARGV[1] IS NULL AND new_doc->>TG_ARGV[0] IS NULL
    AND (old_doc-ARRAY[TG_ARGV[0],TG_ARGV[1]])=(new_doc-ARRAY[TG_ARGV[0],TG_ARGV[1]])
    AND EXISTS (SELECT FROM keys_0281 k WHERE k.actor_id=original_actor AND k.workspace_id=organization
      AND k.author_key=(new_doc->>TG_ARGV[1])::uuid)
  THEN RETURN NEW; END IF;
  RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 contact role change lacks the common proof';
END
$guard$;
CREATE TRIGGER contact_identity_0281 BEFORE UPDATE OF app_user_id,deleted_author_key ON app_data.contacts
FOR EACH ROW EXECUTE FUNCTION pg_temp.guard_contact_identity_0281('app_user_id','deleted_author_key');
CREATE TRIGGER editor_identity_0281 BEFORE UPDATE OF revised_by_app_user_id,deleted_editor_key ON app_data.contact_revisions
FOR EACH ROW EXECUTE FUNCTION pg_temp.guard_contact_identity_0281('revised_by_app_user_id','deleted_editor_key');
CREATE TRIGGER feed_identity_0281 BEFORE UPDATE OF app_user_id,deleted_author_key ON app_data.change_feed
FOR EACH ROW EXECUTE FUNCTION pg_temp.guard_contact_identity_0281('app_user_id','deleted_author_key');

CREATE FUNCTION pg_temp.unlink_cross_family_0281(actor uuid,cycle_id uuid)
RETURNS TABLE(members_changed bigint,report_rows bigint,followup_rows bigint,followup_roles bigint,
  assignments_ended bigint,contact_authors bigint,contact_editors bigint,contact_feeds bigint)
LANGUAGE plpgsql AS $joint$
DECLARE followup_result record; total_report integer;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle_id);
  IF NOT EXISTS (SELECT FROM actor_0226 a JOIN app_private.account_membership_end_completions_v1 m ON m.deletion_request_id=a.cycle
    JOIN app_private.personal_workspace_purge_completions_v1 w USING(deletion_request_id)
    JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
    WHERE a.app_user_id=actor AND a.cycle=cycle_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor AND (inactive_from_utc IS NULL OR inactive_from_utc>now()))
  THEN RAISE EXCEPTION '0281 requires completed account expiry'; END IF;

  IF NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor) THEN
    IF EXISTS (SELECT FROM organization_roles_0281 WHERE actor_id=actor)
    THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 original actor remains without a member interval'; END IF;
    RETURN QUERY SELECT 0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint;
    RETURN;
  END IF;

  IF EXISTS (SELECT FROM contact_roles_0281 r LEFT JOIN app_data.workspaces w USING(workspace_id)
    LEFT JOIN app_data.projects p USING(project_id)
    WHERE r.actor_id=actor AND (w.workspace_kind IS DISTINCT FROM 'organization' OR p.workspace_id IS DISTINCT FROM r.workspace_id
      OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN app_data.project_memberships pm USING(organization_membership_id)
        WHERE m.organization_workspace_id=r.workspace_id AND m.app_user_id=actor AND pm.project_id=r.project_id
          AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> r.event_time
          AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> r.event_time)))
    OR EXISTS (SELECT FROM app_data.contacts c LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(c.contact_id,1)
      WHERE (c.app_user_id=actor OR v.revised_by_app_user_id=actor)
        AND (v.revised_by_app_user_id IS DISTINCT FROM c.app_user_id OR v.revision_kind IS DISTINCT FROM 'submitted'))
    OR EXISTS (SELECT FROM app_data.contact_revisions v JOIN app_data.contacts c USING(contact_id)
      WHERE v.revised_by_app_user_id=actor AND (v.revision_number>c.current_revision OR NOT EXISTS (
        SELECT FROM app_data.contact_revisions first WHERE first.contact_id=c.contact_id AND first.revision_number=1)))
    OR EXISTS (SELECT FROM app_data.change_feed f LEFT JOIN app_data.contacts c ON c.contact_id=f.aggregate_id
      LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(f.aggregate_id,1)
      WHERE (f.app_user_id=actor OR (c.app_user_id=actor AND f.change_type='contact.submitted'))
      AND (f.change_type<>'contact.submitted' OR f.revision_number<>1
        OR (f.app_user_id,f.workspace_id,f.project_id) IS DISTINCT FROM (c.app_user_id,c.workspace_id,c.project_id)
        OR v.revised_by_app_user_id IS DISTINCT FROM f.app_user_id))
    OR EXISTS (SELECT FROM app_data.contact_revision_conflicts f JOIN app_data.contacts c USING(contact_id)
      WHERE f.app_user_id=actor OR c.app_user_id=actor)
    OR EXISTS (SELECT FROM app_data.processed_commands p LEFT JOIN app_data.change_feed f ON f.cursor_token=p.server_cursor
      WHERE p.app_user_id=actor OR f.app_user_id=actor)
    OR EXISTS (SELECT FROM app_data.contact_audit_events e LEFT JOIN app_data.contacts c USING(contact_id)
      WHERE e.app_user_id=actor OR c.app_user_id=actor)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 inconsistent or unproved contact source'; END IF;

  IF EXISTS (SELECT FROM followup_periods_0281 r WHERE r.actor_id=actor
    AND (r.role_at IS NULL OR NOT EXISTS (SELECT FROM app_data.organization_memberships m
      WHERE m.app_user_id=actor AND m.organization_workspace_id=r.workspace_id
        AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> r.role_at)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 follow-up role outside member interval'; END IF;

  INSERT INTO affected_roles_0281 SELECT family,role,relation_id,row_key,workspace_id FROM organization_roles_0281 WHERE actor_id=actor;
  INSERT INTO keys_0281 SELECT actor,organization_workspace_id,gen_random_uuid()
  FROM app_data.organization_memberships WHERE app_user_id=actor GROUP BY organization_workspace_id;
  SELECT count(*) INTO members_changed FROM app_data.organization_memberships WHERE app_user_id=actor;
  IF EXISTS (SELECT FROM affected_roles_0281 a WHERE NOT EXISTS (SELECT FROM keys_0281 k WHERE k.workspace_id=a.workspace_id))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 referenced organization has no author mapping'; END IF;

  -- All phases run under the same outer transaction and due-account lock.
  SELECT * INTO STRICT followup_result FROM pg_temp.unlink_followup_0277(actor,cycle_id);
  IF followup_result.members_changed<>0 THEN RAISE EXCEPTION '0281 follow-up unexpectedly changed membership'; END IF;
  followup_rows:=followup_result.rows_changed;
  followup_roles:=followup_result.roles_changed;
  assignments_ended:=followup_result.assignments_ended;

  UPDATE app_data.contacts c SET app_user_id=NULL,deleted_author_key=k.author_key
  FROM keys_0281 k WHERE k.actor_id=actor AND k.workspace_id=c.workspace_id AND c.app_user_id=actor;
  GET DIAGNOSTICS contact_authors=ROW_COUNT;
  UPDATE app_data.contact_revisions v SET revised_by_app_user_id=NULL,deleted_editor_key=k.author_key
  FROM app_data.contacts c JOIN keys_0281 k USING(workspace_id)
  WHERE k.actor_id=actor AND v.contact_id=c.contact_id AND v.revised_by_app_user_id=actor;
  GET DIAGNOSTICS contact_editors=ROW_COUNT;
  UPDATE app_data.change_feed e SET app_user_id=NULL,deleted_author_key=k.author_key
  FROM keys_0281 k WHERE k.actor_id=actor AND k.workspace_id=e.workspace_id AND e.app_user_id=actor;
  GET DIAGNOSTICS contact_feeds=ROW_COUNT;

  total_report:=pg_temp.unlink_report_roles_0276(actor,cycle_id);
  report_rows:=total_report-members_changed;
  IF report_rows<0 OR EXISTS (SELECT FROM organization_roles_0281 WHERE actor_id=actor)
    OR EXISTS (SELECT FROM affected_roles_0281 b LEFT JOIN organization_roles_0281 r USING(family,role,relation_id,row_key)
      JOIN keys_0281 k ON k.workspace_id=b.workspace_id
      WHERE r.workspace_id IS DISTINCT FROM b.workspace_id OR r.actor_id IS NOT NULL OR r.deleted_key IS DISTINCT FROM k.author_key)
  THEN RAISE EXCEPTION '0281 incomplete cross-family role transition'; END IF;

  DELETE FROM affected_roles_0281;
  DELETE FROM keys_0281;
  RETURN NEXT;
END
$joint$;
