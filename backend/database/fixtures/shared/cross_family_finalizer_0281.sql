\ir joint_report_role_finalizer_0276.sql

-- The existing candidate finalizer still checks its original report
-- provenance. Add the independent same-organization ended key condition
-- across contact editor/author/feed and follow-up roles.
DO $scope$
DECLARE original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text:='  UPDATE app_private.organization_deletion_current SET status=''purging''';
  branch constant text:=$rule$
  IF EXISTS (SELECT FROM pg_temp.organization_roles_0281 r
    WHERE r.workspace_id=requested_organization_workspace_id AND r.deleted_key IS NOT NULL AND NOT EXISTS (
      SELECT FROM app_data.organization_memberships m
      WHERE m.organization_workspace_id=r.workspace_id AND m.app_user_id IS NULL AND m.deleted_author_key=r.deleted_key
        AND m.inactive_from_utc<=now()))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 organization purge archived role scope mismatch'; END IF;
  -- A first submission has the same author as the contact, including the
  -- archived representation. Later revisions have independent editors.
  IF EXISTS (SELECT FROM app_data.contacts c
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(c.contact_id,1)
    WHERE c.workspace_id=requested_organization_workspace_id
      AND (c.deleted_author_key IS NOT NULL OR v.deleted_editor_key IS NOT NULL)
      AND (v.revision_kind IS DISTINCT FROM 'submitted'
        OR (c.app_user_id,c.deleted_author_key) IS DISTINCT FROM (v.revised_by_app_user_id,v.deleted_editor_key)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 organization purge first contact author mismatch'; END IF;
  -- Check both roots. A nullable archived FK does not constrain live feeds,
  -- and aggregate_id has no FK to the contact or its revision.
  IF EXISTS (SELECT FROM app_data.change_feed f
    LEFT JOIN app_data.contacts c ON c.contact_id=f.aggregate_id
    LEFT JOIN app_data.projects p ON p.project_id=f.project_id
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(f.aggregate_id,f.revision_number)
    LEFT JOIN app_data.contact_revisions first ON (first.contact_id,first.revision_number)=(f.aggregate_id,1)
    WHERE (f.change_type IN ('contact.submitted','contact.revised','contact.voided') OR f.deleted_author_key IS NOT NULL)
      AND (f.workspace_id=requested_organization_workspace_id OR c.workspace_id=requested_organization_workspace_id
      OR p.workspace_id=requested_organization_workspace_id)
      AND (c.contact_id IS NULL OR p.workspace_id IS DISTINCT FROM f.workspace_id
        OR (f.workspace_id,f.project_id) IS DISTINCT FROM (c.workspace_id,c.project_id)
        OR v.contact_id IS NULL OR f.revision_number>c.current_revision
        OR (f.change_type='contact.submitted' AND (f.revision_number<>1 OR first.revision_kind IS DISTINCT FROM 'submitted'
          OR (f.app_user_id,f.deleted_author_key) IS DISTINCT FROM (c.app_user_id,c.deleted_author_key)
          OR (first.revised_by_app_user_id,first.deleted_editor_key) IS DISTINCT FROM (c.app_user_id,c.deleted_author_key)))
        OR (f.deleted_author_key IS NOT NULL AND (f.change_type<>'contact.submitted' OR f.revision_number<>1))))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 organization purge contact feed mismatch'; END IF;
$rule$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0281 finalizer anchor drift'; END IF;
  EXECUTE replace(original,anchor,branch||anchor);
END
$scope$;
