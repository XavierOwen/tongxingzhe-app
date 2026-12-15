-- The claim step already orders request locks before the actor row. Include
-- every membership in its sorted governance set, even without a live claim.
-- Taking additional organization locks after that step would invert the order.
DO $scope$
DECLARE
  original pg_proc%ROWTYPE;
  modified text;
  anchor constant text := 'AS c(workspace_id uuid) ORDER BY workspace_id);';
BEGIN
  SELECT * INTO STRICT original FROM pg_proc
  WHERE oid='app_private.unlink_due_account_governance_claims_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor) THEN
    RAISE EXCEPTION '0226 governance lock scope drift';
  END IF;
  modified := replace(original.prosrc,anchor,$locks$AS c(workspace_id uuid)
        UNION SELECT m.organization_workspace_id FROM app_data.organization_memberships m
          WHERE m.app_user_id=trusted_app_user_id ORDER BY workspace_id);$locks$);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,modified);
  IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=original.oid
    AND f.prosrc=modified AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0226 governance metadata drift'; END IF;
END
$scope$;

CREATE TABLE app_private.account_membership_end_completions_v1 (
  deletion_request_id uuid PRIMARY KEY,
  ended_at_utc timestamptz NOT NULL CHECK (isfinite(ended_at_utc))
);
REVOKE ALL ON app_private.account_membership_end_completions_v1 FROM PUBLIC,tongxingzhe_runtime;
CREATE TRIGGER account_membership_end_completions_immutable
BEFORE UPDATE OR DELETE ON app_private.account_membership_end_completions_v1
FOR EACH ROW EXECUTE FUNCTION app_data.reject_promotion_target_audit_mutation();

CREATE FUNCTION app_private.end_due_account_memberships_v1(
  trusted_app_user_id uuid,expected_deletion_request_id uuid
)
RETURNS TABLE(deletion_request_id uuid,ended_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog
AS $function$
DECLARE
  deadline timestamptz;
  completed timestamptz;
  -- The existing owner-assignment validator accepts this time only.
  effective_at constant timestamptz := transaction_timestamp();
  member_ids uuid[];
  project_member_ids uuid[];
  org uuid;
  p uuid;
  capability record;
  has_unfinished boolean;
  unsupported boolean;
BEGIN
  PERFORM app_private.unlink_due_account_governance_claims_v1(trusted_app_user_id,expected_deletion_request_id);
  deadline := app_private.lock_due_account_cycle_v1(trusted_app_user_id,expected_deletion_request_id);
  IF effective_at<deadline THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='membership end requires a transaction starting at or after expiry';
  END IF;
  SELECT receipt.ended_at_utc INTO completed FROM app_private.account_membership_end_completions_v1 receipt
    WHERE receipt.deletion_request_id=expected_deletion_request_id;

  -- 0225 now holds all governance and organization-membership locks and the
  -- actor row. Follow the project and capability validators' lock order.
  member_ids := ARRAY(SELECT m.organization_membership_id FROM app_data.organization_memberships m
    WHERE m.app_user_id=trusted_app_user_id);
  FOR p IN SELECT DISTINCT pm.project_id FROM app_data.project_memberships pm
    WHERE pm.organization_membership_id=ANY(member_ids) ORDER BY pm.project_id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('project-membership:'||p::text||':'||trusted_app_user_id::text,0));
  END LOOP;
  project_member_ids := ARRAY(SELECT pm.project_membership_id FROM app_data.project_memberships pm
    WHERE pm.organization_membership_id=ANY(member_ids) ORDER BY pm.project_membership_id FOR UPDATE NOWAIT);
  FOR capability IN
    SELECT DISTINCT pm.project_id,g.capability_id FROM app_data.management_report_capability_grants g
    JOIN app_data.project_memberships pm USING(project_membership_id)
    WHERE g.project_membership_id=ANY(project_member_ids) ORDER BY pm.project_id,g.capability_id
  LOOP
    PERFORM pg_advisory_xact_lock(hashtextextended('management-report-capability:'||capability.project_id::text
      ||':'||trusted_app_user_id::text||':'||capability.capability_id,0));
  END LOOP;
  PERFORM 1 FROM app_data.management_report_capability_grants g WHERE g.project_membership_id=ANY(project_member_ids)
    ORDER BY g.capability_grant_id FOR UPDATE NOWAIT;
  PERFORM 1 FROM app_data.organization_owner_assignments o WHERE o.organization_membership_id=ANY(member_ids)
    ORDER BY o.organization_owner_assignment_id FOR UPDATE NOWAIT;

  IF EXISTS (
    SELECT FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
    JOIN app_data.projects project USING(project_id)
    WHERE pm.project_membership_id=ANY(project_member_ids) AND project.workspace_id<>m.organization_workspace_id
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='membership end project scope inconsistent'; END IF;

  -- Never shorten a fixed end, produce an empty interval, or close a child
  -- whose start is still in the future. Already ended history is immutable.
  SELECT count(*)>0,coalesce(bool_or(period.active_from_utc>=effective_at OR period.inactive_from_utc IS NOT NULL),false)
  INTO has_unfinished,unsupported FROM (
    SELECT active_from_utc,inactive_from_utc FROM app_data.organization_memberships WHERE organization_membership_id=ANY(member_ids)
    UNION ALL SELECT active_from_utc,inactive_from_utc FROM app_data.organization_owner_assignments WHERE organization_membership_id=ANY(member_ids)
    UNION ALL SELECT active_from_utc,inactive_from_utc FROM app_data.project_memberships WHERE project_membership_id=ANY(project_member_ids)
    UNION ALL SELECT active_from_utc,inactive_from_utc FROM app_data.management_report_capability_grants WHERE project_membership_id=ANY(project_member_ids)
  ) period WHERE period.inactive_from_utc IS NULL OR period.inactive_from_utc>effective_at;
  IF completed IS NOT NULL THEN
    IF has_unfinished OR completed<deadline OR completed>clock_timestamp() THEN
      RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account membership completion inconsistent';
    END IF;
    RETURN QUERY SELECT expected_deletion_request_id,completed;
    RETURN;
  END IF;
  IF unsupported THEN
    RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='membership end requires open current periods';
  END IF;

  UPDATE app_data.management_report_capability_grants SET inactive_from_utc=effective_at
    WHERE project_membership_id=ANY(project_member_ids) AND inactive_from_utc IS NULL;
  UPDATE app_data.project_memberships SET inactive_from_utc=effective_at
    WHERE project_membership_id=ANY(project_member_ids) AND inactive_from_utc IS NULL;
  UPDATE app_data.organization_owner_assignments SET inactive_from_utc=effective_at
    WHERE organization_membership_id=ANY(member_ids) AND inactive_from_utc IS NULL;
  UPDATE app_data.organization_memberships SET inactive_from_utc=effective_at
    WHERE organization_membership_id=ANY(member_ids) AND inactive_from_utc IS NULL;

  IF EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=trusted_app_user_id AND inactive_from_utc IS NULL)
    OR EXISTS (SELECT FROM app_data.organization_owner_assignments WHERE organization_membership_id=ANY(member_ids) AND inactive_from_utc IS NULL)
    OR EXISTS (SELECT FROM app_data.project_memberships WHERE organization_membership_id=ANY(member_ids) AND inactive_from_utc IS NULL)
    OR EXISTS (SELECT FROM app_data.management_report_capability_grants WHERE project_membership_id=ANY(project_member_ids) AND inactive_from_utc IS NULL)
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account membership end incomplete'; END IF;
  FOR org IN SELECT DISTINCT m.organization_workspace_id FROM app_data.organization_memberships m
    WHERE m.app_user_id=trusted_app_user_id ORDER BY m.organization_workspace_id
  LOOP
    PERFORM app_private.require_organization_active_owner_v1(org);
  END LOOP;

  INSERT INTO app_private.account_membership_end_completions_v1 VALUES(expected_deletion_request_id,effective_at);
  RETURN QUERY SELECT expected_deletion_request_id,effective_at;
END
$function$;
REVOKE ALL ON FUNCTION app_private.end_due_account_memberships_v1(uuid,uuid) FROM PUBLIC,tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
    WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.account_membership_end_completions_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.end_due_account_memberships_v1(uuid,uuid) OWNER TO %I',trusted_owner);
END
$owner$;
