-- Reuse the typed follow-up source checks during organization finalization.
-- An ended member key establishes organization scope. The original revision
-- and creation receipt additionally establish the specific actor.
DO $scope$
DECLARE original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text:='  UPDATE app_private.organization_deletion_current SET status=''purging''';
  branch constant text:=$rule$
  -- Two ended authors can legitimately belong to the same organization.
  -- Scope alone cannot prove an archived projection's original revision or
  -- a creation receipt's original target creator.
  IF EXISTS (SELECT FROM pg_temp.projections_0277 p JOIN pg_temp.followup_rows_0277 r USING(relation_id,row_key)
    WHERE r.workspace_id=requested_organization_workspace_id AND p.archived AND p.valid_source IS NOT TRUE)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0284 organization purge follow-up projection mismatch'; END IF;
  IF EXISTS (SELECT FROM app_data.promotion_target_creation_requests c JOIN app_data.promotion_targets p USING(promotion_target_id)
    WHERE p.workspace_id=requested_organization_workspace_id AND (c.deleted_requester_key IS NOT NULL OR p.deleted_creator_key IS NOT NULL)
      AND (c.actor_app_user_id,c.deleted_requester_key,c.deleted_organization_workspace_id) IS DISTINCT FROM
        (p.created_by_app_user_id,p.deleted_creator_key,CASE WHEN p.deleted_creator_key IS NOT NULL THEN p.workspace_id END))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0284 organization purge follow-up creation mismatch'; END IF;
$rule$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0284 finalizer anchor changed'; END IF;
  EXECUTE replace(original,anchor,branch||anchor);
END
$scope$;
