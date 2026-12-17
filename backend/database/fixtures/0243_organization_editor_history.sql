\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
\set subject_0222 'fixture-0243'
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0229_organization_author_scope.sql
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0221;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0221);
SET LOCAL session_replication_role=origin;
\ir shared/author_transition_0232.sql
ALTER TABLE app_data.contact_revisions
  ADD COLUMN deleted_editor_key uuid,
  ALTER COLUMN revised_by_app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(revised_by_app_user_id,deleted_editor_key)=1);

CREATE TEMP VIEW organization_history_0243 AS
SELECT c.contact_id,c.workspace_id,c.app_user_id,c.deleted_author_key,v.revision_number,
  v.revised_by_app_user_id,v.deleted_editor_key,v.snapshot,v.revised_at_utc,v.reason
FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
JOIN app_data.contact_revisions v USING(contact_id)
WHERE w.workspace_kind='organization' AND c.contact_id LIKE 'fixture-0243-%';
CREATE TEMP TABLE before_history_0243 AS TABLE organization_history_0243;

CREATE FUNCTION pg_temp.unlink_roles_0243(actor uuid,cycle uuid)
RETURNS TABLE(contacts_changed bigint,revisions_changed bigint)
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  -- Require coherent organization roots. This sample only includes unbound
  -- contact revisions. Command-linked or conflicted revisions need joint proof.
  IF EXISTS (
    SELECT FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
    JOIN app_data.projects p USING(project_id)
    WHERE w.workspace_kind='organization' AND p.workspace_id<>c.workspace_id
      AND (c.app_user_id=actor OR EXISTS (
        SELECT FROM app_data.contact_revisions v WHERE v.contact_id=c.contact_id AND v.revised_by_app_user_id=actor))
  ) OR EXISTS (
    SELECT FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
    WHERE w.workspace_kind='organization' AND (
      EXISTS (SELECT FROM app_data.contact_revision_conflicts f WHERE f.contact_id=c.contact_id
        AND (f.app_user_id=actor OR c.app_user_id=actor))
      OR EXISTS (SELECT FROM app_data.change_feed g WHERE g.aggregate_id=c.contact_id
        AND (g.app_user_id=actor OR c.app_user_id=actor))
      OR EXISTS (SELECT FROM app_data.contact_audit_events e WHERE e.contact_id=c.contact_id
        AND (e.app_user_id=actor OR c.app_user_id=actor))
      OR EXISTS (SELECT FROM app_data.processed_commands p WHERE p.aggregate_id=c.contact_id
        AND (p.app_user_id=actor OR c.app_user_id=actor)))
  ) THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='linked or inconsistent editor history'; END IF;

  WITH scopes AS MATERIALIZED (
    SELECT c.workspace_id,gen_random_uuid() AS replacement
    FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
    LEFT JOIN app_data.contact_revisions v ON v.contact_id=c.contact_id AND v.revised_by_app_user_id=actor
    WHERE w.workspace_kind='organization' AND (c.app_user_id=actor OR v.contact_id IS NOT NULL)
    GROUP BY c.workspace_id
  ), authors AS (
    UPDATE app_data.contacts c SET app_user_id=NULL,deleted_author_key=s.replacement
    FROM scopes s WHERE c.workspace_id=s.workspace_id AND c.app_user_id=actor RETURNING c.contact_id
  ), editors AS (
    UPDATE app_data.contact_revisions v SET revised_by_app_user_id=NULL,deleted_editor_key=s.replacement
    FROM app_data.contacts c JOIN scopes s USING(workspace_id)
    WHERE v.contact_id=c.contact_id AND v.revised_by_app_user_id=actor RETURNING v.contact_id
  )
  SELECT (SELECT count(*) FROM authors),(SELECT count(*) FROM editors)
  INTO contacts_changed,revisions_changed;
  RETURN NEXT;
END
$$;

DO $roles$
DECLARE a record; result record; saved jsonb:=pg_temp.fixture_database_state(); after_call jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF (SELECT count(*) FROM before_history_0243)<>7
    OR (SELECT count(*) FROM app_private.due_organization_author_scope_v1(a.app_user_id,a.cycle))<>2
  THEN RAISE EXCEPTION '0243 missing two organization controls'; END IF;
  BEGIN
    INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,
      command_type,device_id,aggregate_id,result_code,failure_code)
    VALUES (a.app_user_id,'0243-linked',1,'contact.revise.v1','synthetic',a.subject||'-org-edit-only','conflict','contact_revision_conflict');
    PERFORM pg_temp.unlink_roles_0243(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0243 ignored a linked editor receipt';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'linked or inconsistent editor history' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0243 partial role changes'; END IF;
  SELECT * INTO STRICT result FROM pg_temp.unlink_roles_0243(a.app_user_id,a.cycle);
  IF result.contacts_changed<>1 OR result.revisions_changed<>4
    OR EXISTS (SELECT FROM before_history_0243 o FULL JOIN organization_history_0243 h USING(contact_id,revision_number)
      WHERE (h.workspace_id,h.snapshot,h.revised_at_utc,h.reason) IS DISTINCT FROM
        (o.workspace_id,o.snapshot,o.revised_at_utc,o.reason)
      OR CASE WHEN o.app_user_id=a.app_user_id
        THEN h.app_user_id IS NOT NULL OR h.deleted_author_key IS NULL
        ELSE (h.app_user_id,h.deleted_author_key) IS DISTINCT FROM (o.app_user_id,o.deleted_author_key) END
      OR CASE WHEN o.revised_by_app_user_id=a.app_user_id
        THEN h.revised_by_app_user_id IS NOT NULL OR h.deleted_editor_key IS NULL
        ELSE (h.revised_by_app_user_id,h.deleted_editor_key) IS DISTINCT FROM
          (o.revised_by_app_user_id,o.deleted_editor_key) END)
    OR (SELECT count(DISTINCT deleted_editor_key) FROM organization_history_0243)<>2
    OR EXISTS (SELECT FROM organization_history_0243 GROUP BY workspace_id
      HAVING count(DISTINCT deleted_editor_key)<>1)
    OR EXISTS (SELECT FROM organization_history_0243
      WHERE workspace_id=(SELECT organization_workspace_id FROM organization_0222)
        AND deleted_editor_key IS NOT NULL AND deleted_editor_key IS DISTINCT FROM
          (SELECT DISTINCT deleted_author_key FROM organization_history_0243 WHERE deleted_author_key IS NOT NULL))
    OR EXISTS (SELECT FROM app_private.due_organization_author_scope_v1(a.app_user_id,a.cycle))
    OR (SELECT count(*) FROM app_data.contact_revisions
      WHERE contact_id=a.subject||'-personal-control' AND revised_by_app_user_id=a.app_user_id)<>2
  THEN RAISE EXCEPTION '0243 editor replaced the wrong role or history changed'; END IF;
  after_call:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT result FROM pg_temp.unlink_roles_0243(a.app_user_id,a.cycle);
  IF result.contacts_changed<>0 OR result.revisions_changed<>0 OR after_call IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0243 replay changed history'; END IF;
END
$roles$;
\ir shared/restore_author_schema_0232.sql
ROLLBACK;
