-- Hypothetical only. Keep one organization key per deleted actor and an
-- independent field for each role on a multi-role row.
SAVEPOINT transition_0277;
\if :{?shared_membership_0281}
-- The report candidate already installed the common member representation.
\else
ALTER TABLE app_data.organization_memberships
  ADD COLUMN deleted_author_key uuid, ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1 AND (deleted_author_key IS NULL OR inactive_from_utc IS NOT NULL));
\endif

-- The original creation request has actor in its primary key. Its target ID
-- was already unique and non-null; use that stable key in this experiment
-- and preserve the original live request uniqueness separately.
ALTER TABLE app_data.promotion_target_creation_requests
  DROP CONSTRAINT promotion_target_creation_requests_pkey,
  DROP CONSTRAINT promotion_target_creation_requests_promotion_target_id_key,
  ADD PRIMARY KEY(promotion_target_id), ADD UNIQUE(actor_app_user_id,request_id);

DO $columns$
DECLARE r record;
BEGIN
  FOR r IN TABLE roles_0277 LOOP
    EXECUTE format('ALTER TABLE %s ADD COLUMN %I uuid, ALTER COLUMN %I DROP NOT NULL,
      ADD CHECK (num_nonnulls(%I,%I)=1)',r.relation,r.key_column,r.actor_column,r.actor_column,r.key_column);
  END LOOP;
END
$columns$;
ALTER TABLE app_data.promotion_target_assignments
  ADD CHECK (deleted_assignee_key IS NULL OR ended_at IS NOT NULL);

-- Preserve actor/mutation uniqueness for each archived organization key.
-- Actual relation IDs and project scope also remain available for 0109.
ALTER TABLE app_data.promotion_targets ADD UNIQUE(promotion_target_id,workspace_id),
  ADD UNIQUE(promotion_target_id,workspace_id,deleted_creator_key);
ALTER TABLE app_data.projects ADD UNIQUE(project_id,workspace_id);
ALTER TABLE app_data.promotion_target_institution_relationships ADD UNIQUE(relationship_id,workspace_id);

ALTER TABLE app_data.promotion_target_creation_requests ADD COLUMN deleted_organization_workspace_id uuid,
  ADD CHECK ((deleted_requester_key IS NULL)=(deleted_organization_workspace_id IS NULL)),
  ADD UNIQUE(deleted_organization_workspace_id,deleted_requester_key,request_id),
  ADD FOREIGN KEY (promotion_target_id,deleted_organization_workspace_id,deleted_requester_key)
    REFERENCES app_data.promotion_targets(promotion_target_id,workspace_id,deleted_creator_key);
ALTER TABLE app_data.promotion_target_relationship_conflicts ADD COLUMN deleted_organization_workspace_id uuid,
  ADD CHECK ((deleted_creator_key IS NULL)=(deleted_organization_workspace_id IS NULL)),
  ADD UNIQUE(deleted_organization_workspace_id,deleted_creator_key,mutation_id),
  ADD FOREIGN KEY(promotion_target_id,deleted_organization_workspace_id) REFERENCES app_data.promotion_targets(promotion_target_id,workspace_id),
  ADD FOREIGN KEY(project_id,deleted_organization_workspace_id) REFERENCES app_data.projects(project_id,workspace_id);
ALTER TABLE app_data.promotion_target_relationship_revisions ADD COLUMN deleted_organization_workspace_id uuid,
  ADD CHECK ((deleted_editor_key IS NULL)=(deleted_organization_workspace_id IS NULL)),
  ADD UNIQUE(deleted_organization_workspace_id,deleted_editor_key,mutation_id),
  ADD FOREIGN KEY(promotion_target_id,deleted_organization_workspace_id) REFERENCES app_data.promotion_targets(promotion_target_id,workspace_id),
  ADD FOREIGN KEY(project_id,deleted_organization_workspace_id) REFERENCES app_data.projects(project_id,workspace_id);
ALTER TABLE app_data.promotion_target_institution_relation_revisions ADD COLUMN deleted_organization_workspace_id uuid,
  ADD CHECK ((deleted_editor_key IS NULL)=(deleted_organization_workspace_id IS NULL)),
  ADD UNIQUE(deleted_organization_workspace_id,deleted_editor_key,mutation_id),
  ADD FOREIGN KEY(relationship_id,deleted_organization_workspace_id)
    REFERENCES app_data.promotion_target_institution_relationships(relationship_id,workspace_id);
ALTER TABLE app_data.promotion_target_retention_events ADD UNIQUE(workspace_id,deleted_retention_actor_key,mutation_id);

CREATE TEMP TABLE keys_0277(workspace_id uuid PRIMARY KEY,author_key uuid NOT NULL) ON COMMIT DROP;
CREATE TEMP TABLE changes_0277(relation oid,row_key jsonb,old_document jsonb NOT NULL,new_document jsonb NOT NULL,
  author_key uuid NOT NULL,PRIMARY KEY(relation,row_key)) ON COMMIT DROP;

DO $guards$
DECLARE guard regprocedure; original text; anchor text;
  branch constant text:=$rule$
  IF TG_OP='UPDATE' THEN
    IF EXISTS(SELECT FROM pg_temp.changes_0277 x WHERE x.relation=TG_RELID
      AND x.old_document=to_jsonb(OLD) AND x.new_document=to_jsonb(NEW))
    THEN RETURN NEW; END IF;
  END IF;
$rule$;
BEGIN
  FOREACH guard IN ARRAY ARRAY[
    'app_private.protect_membership_history_v1()'::regprocedure,
    'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
    'app_data.reject_promotion_target_relationship_revision_mutation()'::regprocedure,
    'app_data.validate_promotion_target_institution_relation()'::regprocedure
  ] LOOP
    original:=pg_get_functiondef(guard);
    IF guard='app_data.validate_promotion_target_institution_relation()'::regprocedure THEN
      -- Preserve the existing target type, scope and active-endpoint checks.
      anchor:='  IF TG_OP = ''UPDATE'' AND (';
      IF length(original)-length(replace(original,anchor,''))<>length(anchor) THEN RAISE EXCEPTION '0277 institution history guard drift'; END IF;
      EXECUTE replace(original,anchor,branch||anchor);
    ELSE
      anchor:=E'\nBEGIN\n';
      IF length(original)-length(replace(original,anchor,''))<>length(anchor) THEN RAISE EXCEPTION '0277 history guard drift'; END IF;
      EXECUTE replace(original,anchor,anchor||branch);
    END IF;
  END LOOP;
END
$guards$;

-- The initial and current projection's distinct author roles must agree
-- with the corresponding original revisions. A different historical
-- editor, conflict resolver or institution updater remains independent.
CREATE TEMP VIEW projections_0277 AS
SELECT p.tableoid AS relation_id,jsonb_build_object('promotion_target_id',p.promotion_target_id,'project_id',p.project_id) AS row_key,
  p.established_by_app_user_id AS creator,p.updated_by_app_user_id AS updater,first.changed_by_app_user_id AS initial_actor,last.changed_by_app_user_id AS current_actor,
  (first.revision_number=1 AND last.revision_number=p.current_revision
    AND (p.established_by_app_user_id,p.deleted_establisher_key) IS NOT DISTINCT FROM (first.changed_by_app_user_id,first.deleted_editor_key)
    AND (p.updated_by_app_user_id,p.deleted_updater_key) IS NOT DISTINCT FROM (last.changed_by_app_user_id,last.deleted_editor_key)
    AND p.current_stage=last.new_stage AND p.current_lifecycle_status=last.new_lifecycle_status
    AND p.current_follow_up_note IS NOT DISTINCT FROM last.follow_up_note) AS valid_source,
  (p.deleted_establisher_key IS NOT NULL OR p.deleted_updater_key IS NOT NULL OR first.deleted_editor_key IS NOT NULL OR last.deleted_editor_key IS NOT NULL) AS archived
FROM app_data.promotion_target_project_relationships p
LEFT JOIN app_data.promotion_target_relationship_revisions first ON (first.promotion_target_id,first.project_id,first.revision_number)=(p.promotion_target_id,p.project_id,1)
LEFT JOIN app_data.promotion_target_relationship_revisions last ON (last.promotion_target_id,last.project_id,last.revision_number)=(p.promotion_target_id,p.project_id,p.current_revision)
UNION ALL
SELECT p.tableoid,jsonb_build_object('relationship_id',p.relationship_id),
  p.created_by_app_user_id,p.updated_by_app_user_id,first.changed_by_app_user_id,last.changed_by_app_user_id,
  (first.revision_number=1 AND last.revision_number=p.current_revision
    AND (p.created_by_app_user_id,p.deleted_creator_key) IS NOT DISTINCT FROM (first.changed_by_app_user_id,first.deleted_editor_key)
    AND (p.updated_by_app_user_id,p.deleted_updater_key) IS NOT DISTINCT FROM (last.changed_by_app_user_id,last.deleted_editor_key)
    AND last.new_status=CASE WHEN p.ended_at IS NULL THEN 'active' ELSE 'ended' END
    AND p.ended_at IS NOT DISTINCT FROM last.ended_at),
  (p.deleted_creator_key IS NOT NULL OR p.deleted_updater_key IS NOT NULL OR first.deleted_editor_key IS NOT NULL OR last.deleted_editor_key IS NOT NULL)
FROM app_data.promotion_target_institution_relationships p
LEFT JOIN app_data.promotion_target_institution_relation_revisions first ON (first.relationship_id,first.revision_number)=(p.relationship_id,1)
LEFT JOIN app_data.promotion_target_institution_relation_revisions last ON (last.relationship_id,last.revision_number)=(p.relationship_id,p.current_revision);

\ir end_assignments_0231.sql
CREATE FUNCTION pg_temp.unlink_followup_0277(actor uuid,cycle_id uuid)
RETURNS TABLE(members_changed bigint,rows_changed bigint,roles_changed bigint,assignments_ended bigint)
LANGUAGE plpgsql AS $transition$
DECLARE fact record; spec record; relation_row record; new_document jsonb; key_value uuid; set_clause text; affected bigint;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle_id);
  IF NOT EXISTS (SELECT FROM actor_0226 a JOIN app_private.account_membership_end_completions_v1 m ON m.deletion_request_id=a.cycle
    JOIN app_private.personal_workspace_purge_completions_v1 w USING(deletion_request_id)
    JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
    WHERE a.app_user_id=actor AND a.cycle=cycle_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor AND (inactive_from_utc IS NULL OR inactive_from_utc>now()))
  THEN RAISE EXCEPTION '0277 requires completed account expiry'; END IF;

  IF EXISTS (SELECT FROM role_rows_0277 r LEFT JOIN app_data.workspaces w USING(workspace_id)
      WHERE r.actor_id=actor AND (r.aligned IS NOT TRUE OR w.workspace_kind IS DISTINCT FROM 'organization'
        OR NOT EXISTS (SELECT FROM app_data.organization_memberships m WHERE m.app_user_id=actor AND m.organization_workspace_id=r.workspace_id)))
    OR EXISTS (SELECT FROM projections_0277 p WHERE actor IN (creator,updater,initial_actor,current_actor) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM app_data.promotion_target_creation_requests c JOIN app_data.promotion_targets p USING(promotion_target_id)
      WHERE actor IN (c.actor_app_user_id,p.created_by_app_user_id) AND
        (c.actor_app_user_id,c.deleted_requester_key) IS DISTINCT FROM (p.created_by_app_user_id,p.deleted_creator_key))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0277 inconsistent follow-up source'; END IF;

  -- Assignment closure participates in the same rollback as the identity
  -- changes. The assigned-by role never ends somebody else's assignment.
  assignments_ended:=pg_temp.end_assignments_0231(actor,cycle_id);
  INSERT INTO keys_0277 SELECT organization_workspace_id,gen_random_uuid()
  FROM app_data.organization_memberships WHERE app_user_id=actor GROUP BY organization_workspace_id;
  INSERT INTO changes_0277
  SELECT m.tableoid,jsonb_build_object('organization_membership_id',m.organization_membership_id),to_jsonb(m),
    to_jsonb(m)||jsonb_build_object('app_user_id',NULL,'deleted_author_key',k.author_key),k.author_key
  FROM app_data.organization_memberships m JOIN keys_0277 k ON k.workspace_id=m.organization_workspace_id WHERE m.app_user_id=actor;

  roles_changed:=0;
  FOR fact IN SELECT f.*,k.author_key FROM followup_rows_0277 f JOIN keys_0277 k USING(workspace_id)
    WHERE EXISTS (SELECT FROM roles_0277 r WHERE r.relation=f.relation_id AND (f.document->>r.actor_column)::uuid=actor)
    ORDER BY f.relation_id,f.row_key LOOP
    new_document:=fact.document;
    key_value:=fact.author_key;
    FOR spec IN SELECT * FROM roles_0277 r WHERE r.relation=fact.relation_id AND (fact.document->>r.actor_column)::uuid=actor LOOP
      new_document:=new_document||jsonb_build_object(spec.actor_column,NULL,spec.key_column,key_value);
      roles_changed:=roles_changed+1;
    END LOOP;
    IF fact.document ? 'deleted_organization_workspace_id' THEN
      new_document:=new_document||jsonb_build_object('deleted_organization_workspace_id',fact.workspace_id);
    END IF;
    INSERT INTO changes_0277 VALUES(fact.relation_id,fact.row_key,fact.document,new_document,key_value);
  END LOOP;

  UPDATE app_data.organization_memberships m SET app_user_id=NULL,deleted_author_key=x.author_key
  FROM changes_0277 x WHERE x.relation=m.tableoid AND to_jsonb(m)=x.old_document;
  GET DIAGNOSTICS members_changed=ROW_COUNT;
  rows_changed:=0;
  -- Creation receipt FKs validate the creator key on its target. Move
  -- targets first; other tables keep their original ancestry keys.
  FOR relation_row IN SELECT DISTINCT relation FROM roles_0277 ORDER BY relation LOOP
    SELECT string_agg(format('%1$I=CASE WHEN t.%1$I=$1 THEN NULL ELSE t.%1$I END,
      %2$I=CASE WHEN t.%1$I=$1 THEN x.author_key ELSE t.%2$I END',r.actor_column,r.key_column),', ' ORDER BY r.actor_column)
    INTO set_clause FROM roles_0277 r WHERE r.relation=relation_row.relation;
    IF EXISTS (SELECT FROM pg_attribute a WHERE a.attrelid=relation_row.relation AND a.attname='deleted_organization_workspace_id' AND NOT a.attisdropped)
    THEN set_clause:=set_clause||', deleted_organization_workspace_id=(x.new_document->>''deleted_organization_workspace_id'')::uuid'; END IF;
    -- Handled below in a separate pass for creation requests.
    IF relation_row.relation='app_data.promotion_target_creation_requests'::regclass THEN CONTINUE; END IF;
    EXECUTE format('UPDATE %s t SET %s FROM pg_temp.changes_0277 x WHERE x.relation=t.tableoid AND to_jsonb(t)=x.old_document',
      relation_row.relation,set_clause) USING actor;
    GET DIAGNOSTICS affected=ROW_COUNT;
    rows_changed:=rows_changed+affected;
  END LOOP;
  UPDATE app_data.promotion_target_creation_requests t
  SET actor_app_user_id=NULL,deleted_requester_key=x.author_key,deleted_organization_workspace_id=(x.new_document->>'deleted_organization_workspace_id')::uuid
  FROM changes_0277 x WHERE x.relation=t.tableoid AND to_jsonb(t)=x.old_document;
  GET DIAGNOSTICS affected=ROW_COUNT;
  rows_changed:=rows_changed+affected;

  IF members_changed+rows_changed<>(SELECT count(*) FROM changes_0277)
    OR EXISTS (SELECT FROM role_rows_0277 WHERE actor_id=actor)
    OR EXISTS (SELECT FROM changes_0277 x LEFT JOIN followup_rows_0277 f
      ON (f.relation_id,f.row_key)=(x.relation,x.row_key)
      WHERE x.relation<>'app_data.organization_memberships'::regclass AND f.document IS DISTINCT FROM x.new_document)
    OR EXISTS (SELECT FROM projections_0277 p JOIN changes_0277 x
      ON (p.relation_id,p.row_key)=(x.relation,x.row_key) WHERE p.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM role_rows_0277 r JOIN changes_0277 x
      ON (r.relation_id,r.row_key)=(x.relation,x.row_key) WHERE r.aligned IS NOT TRUE)
  THEN RAISE EXCEPTION '0277 joint follow-up transition incomplete'; END IF;
  DELETE FROM changes_0277;
  DELETE FROM keys_0277;
  RETURN NEXT;
END
$transition$;
