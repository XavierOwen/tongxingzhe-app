-- Extend the workspace operation only. There is no standalone target purge.
CREATE TABLE app_private.account_target_delete_keys_v1 (
  transaction_id xid8 NOT NULL,
  backend_pid integer NOT NULL,
  relation_oid oid NOT NULL,
  row_key jsonb NOT NULL,
  PRIMARY KEY (transaction_id,backend_pid,relation_oid,row_key)
);
REVOKE ALL ON app_private.account_target_delete_keys_v1 FROM PUBLIC,tongxingzhe_runtime;

-- These triggers also protect unrelated append-only tables. Match the exact
-- table and its entire key, and leave the organization branch untouched.
DO $guards$
DECLARE
  item record;
  original pg_proc%ROWTYPE;
  modified text;
  anchor constant text := E'\nBEGIN\n';
BEGIN
  FOR item IN SELECT * FROM (VALUES
    ('app_data.reject_promotion_target_audit_mutation()'::regprocedure,
      $audit$CASE TG_RELID
        WHEN 'app_data.promotion_target_creation_requests'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'actor_app_user_id',to_jsonb(OLD)->'request_id')
        WHEN 'app_data.promotion_target_access_events'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'event_id')
        WHEN 'app_data.promotion_target_retention_events'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'event_id')
      END$audit$),
    ('app_data.reject_promotion_target_relationship_revision_mutation()'::regprocedure,
      $relationship$CASE TG_RELID
        WHEN 'app_data.promotion_target_relationship_revisions'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'promotion_target_id',to_jsonb(OLD)->'project_id',to_jsonb(OLD)->'revision_number')
        WHEN 'app_data.promotion_target_relationship_conflicts'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'conflict_id')
        WHEN 'app_data.promotion_target_relationship_conflict_resolutions'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'conflict_id')
        WHEN 'app_data.promotion_target_institution_relation_revisions'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'relationship_id',to_jsonb(OLD)->'revision_number')
      END$relationship$),
    ('app_data.validate_promotion_target_institution_relation()'::regprocedure,
      $institution$CASE TG_RELID
        WHEN 'app_data.promotion_target_institution_relationships'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'relationship_id')
      END$institution$)
  ) paths(guard,expression) LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=item.guard;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor)
    THEN RAISE EXCEPTION '0224 guard drift: %',item.guard; END IF;
    modified := replace(original.prosrc,anchor,anchor || format($body$  IF TG_OP='DELETE' AND has_schema_privilege(current_user,'app_private','USAGE') THEN
    IF has_table_privilege(current_user,'app_private.account_target_delete_keys_v1','DELETE') THEN
      DELETE FROM app_private.account_target_delete_keys_v1
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()
        AND relation_oid=TG_RELID AND row_key=%s;
      IF FOUND THEN RETURN OLD; END IF;
    END IF;
  END IF;
$body$,item.expression));
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,modified);
    IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=original.oid
      AND f.prosrc=modified AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0224 guard metadata drift: %',item.guard; END IF;
  END LOOP;
END
$guards$;

DO $workspace$
DECLARE
  original pg_proc%ROWTYPE;
  modified text;
  guard constant text := 'IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids))';
  anchor constant text := '  INSERT INTO app_private.personal_definition_delete_keys_v1';
BEGIN
  SELECT * INTO STRICT original FROM pg_proc
    WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.account_target_delete_keys_v1 OWNER TO %I',pg_get_userbyid(original.proowner));
  IF length(original.prosrc)-length(replace(original.prosrc,guard,'')) <> length(guard)
    OR length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor)
  THEN RAISE EXCEPTION '0224 workspace body drift'; END IF;

  -- Do not wait on a generation writer that could need the account lock we
  -- already hold. Lock before inspecting even the non-FK merge records.
  modified := replace(original.prosrc,guard,$scope$IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)) THEN
    PERFORM 1 FROM app_private.personal_target_merge_generation_fence_v1 WHERE fence_key FOR UPDATE NOWAIT;
    IF NOT FOUND THEN
      RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal target merge generation fence is unavailable';
    END IF;
  END IF;
  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1
      WHERE workspace_id=ANY(workspace_ids) OR project_id=ANY(project_ids))$scope$);

  -- 0222 has already checked both ends of each contact link and removed it.
  modified := replace(modified,anchor,$targets$  DECLARE
    target_ids uuid[];
    institution_ids uuid[];
    conflict_ids uuid[];
  BEGIN
    target_ids := ARRAY(SELECT promotion_target_id FROM app_data.promotion_targets
      WHERE workspace_id=ANY(workspace_ids) ORDER BY promotion_target_id FOR UPDATE);
    institution_ids := ARRAY(SELECT relationship_id FROM app_data.promotion_target_institution_relationships
      WHERE workspace_id=ANY(workspace_ids) ORDER BY relationship_id FOR UPDATE);
    conflict_ids := ARRAY(SELECT conflict_id FROM app_data.promotion_target_relationship_conflicts
      WHERE promotion_target_id=ANY(target_ids));

    IF EXISTS (SELECT FROM app_private.personal_target_merge_generation_members_v1 WHERE promotion_target_id=ANY(target_ids))
      OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE promotion_target_id=ANY(target_ids))
      OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts
        WHERE first_target_id=ANY(target_ids) OR second_target_id=ANY(target_ids))
      OR EXISTS (SELECT FROM app_private.personal_target_assignment_end_events_v1 e
        JOIN app_data.promotion_target_assignments a USING(assignment_id) WHERE a.promotion_target_id=ANY(target_ids))
      OR EXISTS (SELECT FROM app_data.contact_target_links WHERE promotion_target_id=ANY(target_ids))
    THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal target dependencies remain'; END IF;

    IF EXISTS (SELECT FROM app_data.promotion_target_assignments WHERE promotion_target_id=ANY(target_ids)
        AND (app_user_id<>trusted_app_user_id OR assigned_by_app_user_id<>trusted_app_user_id))
      OR EXISTS (SELECT FROM app_data.promotion_target_creation_requests WHERE promotion_target_id=ANY(target_ids)
        AND actor_app_user_id<>trusted_app_user_id)
      OR EXISTS (
        SELECT FROM (
          SELECT workspace_id,promotion_target_id,actor_app_user_id FROM app_data.promotion_target_access_events
          UNION ALL SELECT workspace_id,promotion_target_id,actor_app_user_id FROM app_data.promotion_target_retention_events
        ) e JOIN app_data.promotion_targets t USING(promotion_target_id)
        WHERE (e.workspace_id=ANY(workspace_ids) OR e.promotion_target_id=ANY(target_ids))
          AND (e.workspace_id<>t.workspace_id OR e.actor_app_user_id<>trusted_app_user_id)
      ) OR EXISTS (
        SELECT FROM app_data.promotion_target_project_relationships r
        JOIN app_data.promotion_targets t USING(promotion_target_id) JOIN app_data.projects p USING(project_id)
        WHERE (r.promotion_target_id=ANY(target_ids) OR r.project_id=ANY(project_ids))
          AND (t.workspace_id<>p.workspace_id OR r.established_by_app_user_id<>trusted_app_user_id
            OR r.updated_by_app_user_id<>trusted_app_user_id OR r.merge_generation_id IS NOT NULL)
      ) OR EXISTS (
        SELECT FROM app_data.promotion_target_relationship_revisions r
        LEFT JOIN app_data.promotion_target_relationship_conflicts c ON c.conflict_id=r.resolved_conflict_id
        WHERE r.promotion_target_id=ANY(target_ids) AND (r.changed_by_app_user_id<>trusted_app_user_id
          OR r.merge_generation_id IS NOT NULL OR c.promotion_target_id<>r.promotion_target_id OR c.project_id<>r.project_id)
      ) OR EXISTS (SELECT FROM app_data.promotion_target_relationship_conflicts WHERE conflict_id=ANY(conflict_ids)
        AND created_by_app_user_id<>trusted_app_user_id)
      OR EXISTS (SELECT FROM app_data.promotion_target_relationship_conflict_resolutions WHERE conflict_id=ANY(conflict_ids)
        AND resolved_by_app_user_id<>trusted_app_user_id)
      OR EXISTS (
        SELECT FROM app_data.promotion_target_institution_relationships r
        JOIN app_data.promotion_targets p ON p.promotion_target_id=r.person_target_id
        JOIN app_data.promotion_targets i ON i.promotion_target_id=r.institution_target_id
        WHERE (r.workspace_id=ANY(workspace_ids) OR r.person_target_id=ANY(target_ids) OR r.institution_target_id=ANY(target_ids))
          AND (r.workspace_id<>p.workspace_id OR r.workspace_id<>i.workspace_id
            OR r.created_by_app_user_id<>trusted_app_user_id OR r.updated_by_app_user_id<>trusted_app_user_id
            OR r.person_merge_generation_id IS NOT NULL OR r.institution_merge_generation_id IS NOT NULL)
      ) OR EXISTS (SELECT FROM app_data.promotion_target_institution_relation_revisions WHERE relationship_id=ANY(institution_ids)
        AND (changed_by_app_user_id<>trusted_app_user_id OR person_merge_generation_id IS NOT NULL OR institution_merge_generation_id IS NOT NULL))
      OR EXISTS (SELECT FROM app_data.promotion_target_retention_policies WHERE workspace_id=ANY(workspace_ids)
        AND updated_by_app_user_id<>trusted_app_user_id)
      OR EXISTS (SELECT FROM app_data.promotion_target_stage_aliases WHERE project_id=ANY(project_ids)
        AND updated_by_app_user_id<>trusted_app_user_id)
    THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal target scope inconsistent'; END IF;

    INSERT INTO app_private.account_target_delete_keys_v1
    SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(actor_app_user_id,request_id)
    FROM app_data.promotion_target_creation_requests WHERE promotion_target_id=ANY(target_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(event_id)
    FROM app_data.promotion_target_access_events WHERE promotion_target_id=ANY(target_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(event_id)
    FROM app_data.promotion_target_retention_events WHERE promotion_target_id=ANY(target_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(promotion_target_id,project_id,revision_number)
    FROM app_data.promotion_target_relationship_revisions WHERE promotion_target_id=ANY(target_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(conflict_id)
    FROM app_data.promotion_target_relationship_conflicts WHERE conflict_id=ANY(conflict_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(conflict_id)
    FROM app_data.promotion_target_relationship_conflict_resolutions WHERE conflict_id=ANY(conflict_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(relationship_id)
    FROM app_data.promotion_target_institution_relationships WHERE relationship_id=ANY(institution_ids)
    UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(relationship_id,revision_number)
    FROM app_data.promotion_target_institution_relation_revisions WHERE relationship_id=ANY(institution_ids);

    DELETE FROM app_data.promotion_target_access_events WHERE promotion_target_id=ANY(target_ids);
    DELETE FROM app_data.promotion_target_assignments WHERE promotion_target_id=ANY(target_ids);
    DELETE FROM app_data.promotion_target_creation_requests WHERE promotion_target_id=ANY(target_ids);
    DELETE FROM app_data.promotion_target_institution_relation_revisions WHERE relationship_id=ANY(institution_ids);
    DELETE FROM app_data.promotion_target_institution_relationships WHERE relationship_id=ANY(institution_ids);
    DELETE FROM app_data.promotion_target_relationship_conflict_resolutions WHERE conflict_id=ANY(conflict_ids);
    DELETE FROM app_data.promotion_target_relationship_revisions WHERE promotion_target_id=ANY(target_ids);
    DELETE FROM app_data.promotion_target_relationship_conflicts WHERE conflict_id=ANY(conflict_ids);
    DELETE FROM app_data.promotion_target_project_relationships WHERE promotion_target_id=ANY(target_ids);
    DELETE FROM app_data.promotion_target_retention_events WHERE promotion_target_id=ANY(target_ids);
    DELETE FROM app_data.promotion_target_retention_policies WHERE workspace_id=ANY(workspace_ids);
    DELETE FROM app_data.promotion_target_stage_aliases WHERE project_id=ANY(project_ids);
    DELETE FROM app_data.promotion_targets WHERE promotion_target_id=ANY(target_ids);
    IF EXISTS (SELECT FROM app_private.account_target_delete_keys_v1
        WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid())
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids))
    THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal target purge incomplete'; END IF;
  END;

$targets$ || anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,modified);
  IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=original.oid
    AND f.prosrc=modified AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0224 workspace metadata drift'; END IF;
END
$workspace$;
