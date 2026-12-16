-- Synthetic experiment only. The previous 0233 mismatch control stays intact.
\set ON_ERROR_STOP on
SAVEPOINT joint_actor_0235;
ALTER TABLE app_data.contacts
  ADD UNIQUE (contact_id,workspace_id,project_id,deleted_author_key);
ALTER TABLE app_data.contact_revision_conflicts
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD CONSTRAINT matching_deleted_author_0235
    FOREIGN KEY (contact_id,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts (contact_id,workspace_id,project_id,deleted_author_key);
-- Keep command uniqueness for a deleted contributor within one organization.
CREATE UNIQUE INDEX conflict_commands_0235 ON app_data.contact_revision_conflicts
  (workspace_id,deleted_author_key,command_id) WHERE deleted_author_key IS NOT NULL;

CREATE FUNCTION pg_temp.apply_joint_0235(actor uuid,cycle uuid)
RETURNS TABLE(contacts_changed bigint,conflicts_changed bigint)
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  -- Verify both directions before replacing either identity. A conflict may
  -- have a different owner, or refer to a contact in a different workspace.
  IF EXISTS (
    SELECT FROM app_data.contact_revision_conflicts f
    JOIN app_data.contacts c USING(contact_id)
    JOIN app_data.workspaces w ON w.workspace_id=c.workspace_id
    WHERE (actor=c.app_user_id OR actor=f.app_user_id)
      AND (w.workspace_kind='organization' OR f.workspace_id<>c.workspace_id)
      AND (c.app_user_id,c.workspace_id,c.project_id) IS DISTINCT FROM
          (f.app_user_id,f.workspace_id,f.project_id)
  ) THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='inconsistent conflict source'; END IF;
  WITH replacements AS MATERIALIZED (
    SELECT workspace_id,gen_random_uuid() AS replacement
    FROM (SELECT DISTINCT c.workspace_id FROM app_data.contacts c
      JOIN app_data.workspaces w USING(workspace_id)
      WHERE c.app_user_id=actor AND w.workspace_kind='organization') orgs
  ), changed AS (
    UPDATE app_data.contacts c SET app_user_id=NULL,deleted_author_key=r.replacement
    FROM replacements r WHERE c.workspace_id=r.workspace_id AND c.app_user_id=actor
    RETURNING c.contact_id,c.deleted_author_key
  ), aligned AS (
    UPDATE app_data.contact_revision_conflicts f
    SET app_user_id=NULL,deleted_author_key=c.deleted_author_key
    FROM changed c WHERE f.contact_id=c.contact_id AND f.app_user_id=actor
    RETURNING f.conflict_id
  )
  SELECT (SELECT count(*) FROM changed),(SELECT count(*) FROM aligned)
  INTO contacts_changed,conflicts_changed;
  RETURN NEXT;
END
$$;

CREATE FUNCTION pg_temp.unlink_joint_0235(actor uuid,cycle uuid)
RETURNS TABLE(contacts_changed bigint,conflicts_changed bigint)
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  -- 0109 uses the original account plus command id to find these receipts.
  IF EXISTS (
    SELECT FROM app_data.contact_revision_conflicts f
    JOIN app_data.workspaces w USING(workspace_id)
    JOIN app_data.processed_commands p ON p.app_user_id=f.app_user_id
      AND p.command_id IN (f.command_id,f.resolution_command_id)
    WHERE f.app_user_id=actor AND w.workspace_kind='organization'
  ) THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='linked command requires joint handling'; END IF;

  RETURN QUERY SELECT * FROM pg_temp.apply_joint_0235(actor,cycle);
END
$$;

UPDATE app_data.contacts SET current_revision=3 WHERE contact_id='0227-report-1-0-1';
INSERT INTO app_data.contact_revision_conflicts(app_user_id,command_id,contact_id,workspace_id,
  project_id,base_revision,current_revision,conflicting_fields,base_snapshot,current_snapshot,
  proposed_snapshot,status,resolution_command_id,resolution_revision,resolved_at_utc)
SELECT c.app_user_id,'0235-'||s,c.contact_id,c.workspace_id,c.project_id,1,2,
  ARRAY['channel'],'{"v":1}','{"v":2}','{"v":3}',s,
  CASE WHEN s='resolved' THEN '0235-resolution' END,
  CASE WHEN s='resolved' THEN 3 END,CASE WHEN s='resolved' THEN now() END
FROM app_data.contacts c CROSS JOIN (VALUES ('pending'),('resolved')) states(s)
WHERE c.contact_id='0227-report-1-0-1';

\ir conflict_receipt_scope_0238.sql
\ir joint_receipt_key_0239.sql
DO $proof$
DECLARE
  a record; changed record; saved jsonb; after_call jsonb; cmd text;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  saved := pg_temp.fixture_database_state();
  FOREACH cmd IN ARRAY ARRAY['0235-pending','0235-resolution'] LOOP
    BEGIN
      INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,
        command_type,device_id,aggregate_id,result_code,failure_code)
      VALUES(a.app_user_id,cmd,1,'contact.revise.v1','synthetic','0227-report-1-0-1','conflict','revision_conflict');
      PERFORM pg_temp.unlink_joint_0235(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0235 missed command reference';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'linked command requires joint handling' THEN RAISE; END IF;
    END;
  END LOOP;
  BEGIN
    UPDATE app_data.contact_revision_conflicts SET app_user_id=(SELECT second_author_id FROM report_fixture_0227)
      WHERE contact_id='0227-report-1-0-1' AND status='pending';
    PERFORM pg_temp.unlink_joint_0235(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0235 accepted inconsistent actor';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'inconsistent conflict source' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0235 partial changes'; END IF;
  SELECT * INTO STRICT changed FROM pg_temp.unlink_joint_0235(a.app_user_id,a.cycle);
  IF changed.contacts_changed<>20 OR changed.conflicts_changed<>2
    OR EXISTS (SELECT FROM app_data.contact_revision_conflicts f JOIN app_data.contacts c USING(contact_id)
      WHERE c.contact_id='0227-report-1-0-1' AND
       (f.app_user_id IS NOT NULL OR f.deleted_author_key IS NULL OR f.deleted_author_key IS DISTINCT FROM c.deleted_author_key))
    OR (SELECT report FROM mixed_report_0232) IS DISTINCT FROM (SELECT report FROM mixed_before_0232)
  THEN RAISE EXCEPTION '0235 inconsistent replacement or report'; END IF;
  after_call := pg_temp.fixture_database_state();
  IF EXISTS (SELECT value-'app_user_id'-'deleted_author_key' FROM jsonb_array_elements(saved->'app_data.contact_revision_conflicts')
    EXCEPT ALL SELECT value-'app_user_id'-'deleted_author_key' FROM jsonb_array_elements(after_call->'app_data.contact_revision_conflicts'))
  THEN RAISE EXCEPTION '0235 conflict history changed'; END IF;
  BEGIN
    UPDATE app_data.contact_revision_conflicts SET deleted_author_key=gen_random_uuid()
    WHERE contact_id='0227-report-1-0-1' AND status='resolved';
    RAISE EXCEPTION '0235 accepted a different conflict key';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  SELECT * INTO STRICT changed FROM pg_temp.unlink_joint_0235(a.app_user_id,a.cycle);
  IF changed.contacts_changed<>0 OR changed.conflicts_changed<>0 OR after_call IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0235 unstable retry'; END IF;
END
$proof$;

\ir conflict_receipt_scope_0238.sql
SET CONSTRAINTS ALL DEFERRED;
\ir seed_organization_expiry_0233.sql
DO $purge$
DECLARE w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233); receipt record; replay record;
BEGIN
  SELECT * INTO STRICT receipt FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF receipt IS DISTINCT FROM replay OR receipt.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=w)
    OR EXISTS (SELECT FROM app_data.contact_revision_conflicts WHERE workspace_id=w)
  THEN RAISE EXCEPTION '0235 conflict or contact left after purge'; END IF;
END
$purge$;
ROLLBACK TO joint_actor_0235;
