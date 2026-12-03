-- Calendar v2 has its own original-region publication history. Existing release/read
-- contracts continue to use their existing snapshots and comparison lineage.
CREATE TABLE app_private.management_original_region_week_v2_releases (
  release_request_id uuid PRIMARY KEY CONSTRAINT original_region_week_v2_request_fk
    REFERENCES app_private.management_report_release_request_claims(release_request_id),
  requested_by_app_user_id uuid NOT NULL CONSTRAINT original_region_week_v2_actor_fk
    REFERENCES app_data.app_users(app_user_id),
  organization_workspace_id uuid NOT NULL CONSTRAINT original_region_week_v2_workspace_fk
    REFERENCES app_data.workspaces(workspace_id),
  organization_membership_id uuid NOT NULL CONSTRAINT original_region_week_v2_org_member_fk
    REFERENCES app_data.organization_memberships(organization_membership_id),
  project_membership_id uuid NOT NULL CONSTRAINT original_region_week_v2_project_member_fk
    REFERENCES app_data.project_memberships(project_membership_id),
  capability_grant_id uuid NOT NULL CONSTRAINT original_region_week_v2_grant_fk
    REFERENCES app_data.management_report_capability_grants(capability_grant_id),
  project_id uuid NOT NULL CONSTRAINT original_region_week_v2_project_fk REFERENCES app_data.projects(project_id),
  reporting_time_zone_version_number integer NOT NULL CHECK (reporting_time_zone_version_number > 0),
  reporting_time_zone text NOT NULL,
  data_cutoff_utc timestamptz NOT NULL CHECK (isfinite(data_cutoff_utc)),
  source_change_sequence bigint NOT NULL CHECK (source_change_sequence >= 0),
  snapshot_id uuid,
  prior_snapshot_id uuid,
  protected_report jsonb,
  result_status text NOT NULL,
  reason_codes jsonb NOT NULL CHECK (jsonb_typeof(reason_codes) = 'array'),
  result_document jsonb NOT NULL CHECK (jsonb_typeof(result_document) = 'object'),
  UNIQUE (project_id, snapshot_id),
  CONSTRAINT original_region_week_v2_zone_fk FOREIGN KEY (project_id, reporting_time_zone_version_number)
    REFERENCES app_private.project_reporting_time_zone_versions(project_id, version_number),
  CONSTRAINT original_region_week_v2_prior_fk FOREIGN KEY (project_id, prior_snapshot_id)
    REFERENCES app_private.management_original_region_week_v2_releases(project_id, snapshot_id),
  CHECK (snapshot_id IS NULL OR snapshot_id IS DISTINCT FROM prior_snapshot_id),
  CHECK (
    (result_status = 'approved_baseline' AND snapshot_id IS NOT NULL AND prior_snapshot_id IS NULL
      AND protected_report IS NOT NULL AND reason_codes = '[]'::jsonb)
    OR (result_status = 'approved' AND snapshot_id IS NOT NULL AND prior_snapshot_id IS NOT NULL
      AND protected_report IS NOT NULL AND reason_codes = '[]'::jsonb)
    OR (result_status = 'blocked' AND snapshot_id IS NULL
      AND protected_report IS NULL AND jsonb_array_length(reason_codes) > 0)
  ),
  CHECK (protected_report IS NULL OR (
    jsonb_typeof(protected_report) = 'object'
    AND protected_report->>'project_id' = project_id::text
    AND protected_report->>'report_version' = '2'
    AND protected_report->'source_change_sequence' = to_jsonb(source_change_sequence)
    AND protected_report->>'query_fingerprint' = 'management-report:contact_sessions_by_original_region_two_periods:v2'
    AND protected_report->>'reporting_time_zone_version_number' = reporting_time_zone_version_number::text
    AND protected_report #>> '{periods,reporting_time_zone}' = reporting_time_zone
  ) IS TRUE),
  CHECK ((result_document->>'release_request_id' = release_request_id::text
    AND result_document->>'project_id' = project_id::text
    AND result_document->>'report_version' = '2'
    AND result_document->'source_change_sequence' = to_jsonb(source_change_sequence)
    AND result_document->>'result_status' = result_status
    AND result_document->'reason_codes' = reason_codes
    AND result_document->>'released_snapshot_id' IS NOT DISTINCT FROM snapshot_id::text
    AND result_document->>'compared_snapshot_id' IS NOT DISTINCT FROM prior_snapshot_id::text) IS TRUE)
);

CREATE INDEX management_original_region_week_v2_releases_latest
ON app_private.management_original_region_week_v2_releases (project_id, data_cutoff_utc DESC, snapshot_id DESC)
WHERE snapshot_id IS NOT NULL;

REVOKE ALL ON TABLE app_private.management_original_region_week_v2_releases FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER a_org_report_write_fence
BEFORE INSERT ON app_private.management_original_region_week_v2_releases
FOR EACH ROW EXECUTE FUNCTION app_private.require_active_organization_report_write_v1();

CREATE TRIGGER management_original_region_week_v2_releases_immutable
BEFORE UPDATE OR DELETE ON app_private.management_original_region_week_v2_releases
FOR EACH ROW EXECUTE FUNCTION app_private.reject_management_report_history_mutation();

-- Preserve the original-region shape and shared-cell rules. Existing archived
-- reports keep their saved UTC bounds after a change to the timezone database.
DO $calendar_contract$
DECLARE
  validator_body text;
  assessor_body text;
  keys_anchor text := $anchor$      'report_id', 'report_version', 'metric_id', 'metric_version',$anchor$;
  version_anchor text := $anchor$requested_report->'report_version' <> '1'::jsonb$anchor$;
  legacy_fingerprint text := 'management-report:contact_sessions_by_original_region_two_periods:v1';
  legacy_calculation_end text := $anchor$  IF requested_report->'periods' IS DISTINCT FROM expected_periods THEN$anchor$;
  legacy_validator text := 'app_private.validate_management_original_region_report_document_v1(';
  zone_anchor text := $anchor$    OR requested_earlier_report->'periods'->>'reporting_time_zone'$anchor$;
  start_pos integer;
  end_pos integer;
BEGIN
  SELECT prosrc INTO STRICT validator_body FROM pg_proc
  WHERE oid = 'app_private.validate_management_original_region_report_document_v1(jsonb)'::regprocedure;

  start_pos := strpos(validator_body, '  expected_periods = COALESCE(');
  end_pos := strpos(validator_body, legacy_calculation_end);
  IF start_pos = 0 OR end_pos <= start_pos
    OR length(validator_body) - length(replace(validator_body, keys_anchor, '')) <> 2 * length(keys_anchor)
    OR length(validator_body) - length(replace(validator_body, version_anchor, '')) <> length(version_anchor)
    OR length(validator_body) - length(replace(validator_body, legacy_fingerprint, '')) <> length(legacy_fingerprint)
    OR length(validator_body) - length(replace(validator_body, 'iso_week_monday_v1', '')) <> length('iso_week_monday_v1')
    OR position('app_private.management_original_region_report_release_attempts' IN substring(validator_body FROM start_pos FOR end_pos-start_pos)) = 0
  THEN
    RAISE EXCEPTION '0172 legacy original-region validator anchors changed';
  END IF;
  validator_body := overlay(validator_body PLACING $calendar$  expected_periods = COALESCE(
    (
      SELECT saved.protected_report->'periods'
      FROM app_private.management_original_region_week_v2_releases AS saved
      WHERE saved.project_id = (requested_report->>'project_id')::uuid
        AND saved.snapshot_id IS NOT NULL
        AND saved.data_cutoff_utc >= report_data_cutoff
        AND saved.data_cutoff_utc < report_data_cutoff + interval '1 millisecond'
        AND saved.protected_report = requested_report
      LIMIT 1
    ),
    app_private.resolve_management_report_periods_v2(
      requested_report->'periods'->>'reporting_time_zone',
      report_data_cutoff
    )
  );
$calendar$ FROM start_pos FOR end_pos-start_pos);
  validator_body := replace(validator_body, keys_anchor, keys_anchor || E'\n      ''reporting_time_zone_version_number'',');
  validator_body := replace(validator_body, version_anchor, $version$requested_report->'report_version' IS DISTINCT FROM '2'::jsonb
    OR jsonb_typeof(requested_report->'reporting_time_zone_version_number') IS DISTINCT FROM 'number'
    OR requested_report->>'reporting_time_zone_version_number' !~ '^[1-9][0-9]*$'$version$);
  validator_body := replace(replace(validator_body, legacy_fingerprint,
    'management-report:contact_sessions_by_original_region_two_periods:v2'), 'iso_week_monday_v1', 'iso_week_monday_v2');
  EXECUTE format($ddl$
    CREATE FUNCTION app_private.validate_management_original_region_week_v2_document(requested_report jsonb)
    RETURNS void LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS %L
  $ddl$, validator_body);

  SELECT prosrc INTO STRICT assessor_body FROM pg_proc
  WHERE oid = 'app_private.assess_management_original_region_report_pair_release_v1(jsonb,jsonb)'::regprocedure;
  IF length(assessor_body) - length(replace(assessor_body, legacy_validator, '')) <> 2 * length(legacy_validator)
    OR length(assessor_body) - length(replace(assessor_body, zone_anchor, '')) <> length(zone_anchor)
    OR length(assessor_body) - length(replace(assessor_body, 'management_original_region_report_pair_release_v1', ''))
      <> length('management_original_region_report_pair_release_v1')
  THEN
    RAISE EXCEPTION '0172 legacy original-region pair assessment anchors changed';
  END IF;
  assessor_body := replace(assessor_body, legacy_validator, 'app_private.validate_management_original_region_week_v2_document(');
  assessor_body := replace(assessor_body, zone_anchor,
    $revision$    OR requested_earlier_report->'reporting_time_zone_version_number'
      IS DISTINCT FROM requested_later_report->'reporting_time_zone_version_number'
$revision$ || zone_anchor);
  assessor_body := replace(assessor_body, 'management_original_region_report_pair_release_v1', 'management_original_region_week_v2_pair_release');
  EXECUTE format($ddl$
    CREATE FUNCTION app_private.assess_management_original_region_week_v2_pair_release(
      requested_earlier_report jsonb, requested_later_report jsonb
    ) RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS %L
  $ddl$, assessor_body);
END
$calendar_contract$;

CREATE FUNCTION app_private.release_management_original_region_week_v2(
  requested_release_request_id uuid,
  requested_app_user_id uuid,
  requested_project_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SET search_path = pg_catalog
AS $function$
DECLARE
  claim_family constant text := 'original_region_management_report_week_v2_release';
  fingerprint constant text := 'management-report:contact_sessions_by_original_region_two_periods:v2';
  prior_release app_private.management_original_region_week_v2_releases%ROWTYPE;
  existing_release app_private.management_original_region_week_v2_releases%ROWTYPE;
  authorization_evidence jsonb;
  time_zone_version app_private.project_reporting_time_zone_versions%ROWTYPE;
  cutoff timestamptz;
  candidate_report jsonb;
  change_sequence_value bigint;
  source_tree_version text;
  source_content_fingerprint text;
  executor_error text;
  pair_result jsonb;
  shared_period_count integer := 0;
  assessed_cell_count integer := 0;
  new_snapshot_id uuid;
  new_status text;
  new_reasons jsonb := '[]'::jsonb;
  receipt jsonb;
BEGIN
  IF requested_release_request_id IS NULL OR requested_app_user_id IS NULL OR requested_project_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid original-region calendar v2 release request';
  END IF;
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION USING ERRCODE = '0A000', MESSAGE = 'original-region calendar v2 release requires read committed';
  END IF;

  -- Use the established release lock order and recheck current scope before replay.
  PERFORM app_private.resolve_management_report_authorization_v1(
    requested_app_user_id, requested_project_id, 'release_management_reports'
  );
  PERFORM pg_advisory_xact_lock(hashtextextended('management-report-release-request:' || requested_release_request_id::text, 0));
  PERFORM app_private.resolve_management_report_authorization_v1(
    requested_app_user_id, requested_project_id, 'release_management_reports'
  );
  IF app_private.organization_purge_request_completed_v1(claim_family, requested_release_request_id) THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'original-region calendar v2 release request was purged';
  END IF;
  SELECT * INTO existing_release FROM app_private.management_original_region_week_v2_releases
  WHERE release_request_id = requested_release_request_id;
  IF FOUND THEN
    IF existing_release.requested_by_app_user_id <> requested_app_user_id OR existing_release.project_id <> requested_project_id THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'original-region calendar v2 release idempotency conflict';
    END IF;
    RETURN existing_release.result_document;
  END IF;
  IF EXISTS (
    SELECT 1 FROM app_private.management_report_release_request_claims WHERE release_request_id = requested_release_request_id
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'release request id was already used by another report contract';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('project-reporting-time-zone:' || requested_project_id::text, 0));
  PERFORM pg_advisory_xact_lock(hashtextextended('management-report-release-lineage:' || requested_project_id::text || ':' || fingerprint, 0));
  authorization_evidence := app_private.resolve_management_report_authorization_v1(
    requested_app_user_id, requested_project_id, 'release_management_reports'
  );
  cutoff := (authorization_evidence->>'reference_at_utc')::timestamptz;

  SELECT * INTO time_zone_version FROM app_private.project_reporting_time_zone_versions
  WHERE project_id = requested_project_id AND effective_from_utc <= cutoff
  ORDER BY effective_from_utc DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'project reporting time zone is not configured';
  END IF;

  SELECT * INTO prior_release FROM app_private.management_original_region_week_v2_releases
  WHERE project_id = requested_project_id AND snapshot_id IS NOT NULL
  ORDER BY data_cutoff_utc DESC, snapshot_id DESC LIMIT 1;

  change_sequence_value := coalesce(prior_release.source_change_sequence, 0);
  source_tree_version := prior_release.protected_report #>> '{source_tree_context,source_tree_version}';
  source_content_fingerprint := prior_release.protected_report #>> '{source_tree_context,source_content_fingerprint}';

  IF prior_release.snapshot_id IS NOT NULL
    AND prior_release.reporting_time_zone_version_number <> time_zone_version.version_number THEN
    new_status := 'blocked';
    new_reasons := jsonb_build_array('release_time_zone_revision_changed');
  ELSE
    BEGIN
      candidate_report := app_private.execute_management_original_region_contact_session_report_v2(requested_project_id, cutoff);
    EXCEPTION WHEN SQLSTATE '55000' THEN
      GET STACKED DIAGNOSTICS executor_error = MESSAGE_TEXT;
      IF executor_error NOT IN (
        'original region report attribution evidence is not reportable',
        'original region report city lineage is inconsistent',
        'original region report source tree release is unavailable',
        'original region report source tree has no cities',
        'original region report source tree has nested cities'
      ) THEN
        RAISE;
      END IF;
    END;

    IF candidate_report->>'result_status' IS DISTINCT FROM 'completed' THEN
      new_status := 'blocked';
      new_reasons := CASE WHEN candidate_report->>'reason_code' = 'source_tree_mixed'
        THEN jsonb_build_array('release_source_tree_mixed')
        ELSE jsonb_build_array('release_source_tree_unavailable')
      END;
    ELSE
      PERFORM app_private.validate_management_original_region_week_v2_document(candidate_report);
      IF candidate_report->>'reporting_time_zone_version_number' IS DISTINCT FROM time_zone_version.version_number::text
        OR candidate_report #>> '{periods,reporting_time_zone}' IS DISTINCT FROM time_zone_version.reporting_time_zone
      THEN
        RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'original-region calendar v2 calculation context changed';
      END IF;
      change_sequence_value := (candidate_report->>'source_change_sequence')::bigint;
      source_tree_version := candidate_report #>> '{source_tree_context,source_tree_version}';
      source_content_fingerprint := candidate_report #>> '{source_tree_context,source_content_fingerprint}';

      IF prior_release.snapshot_id IS NULL THEN
        new_status := 'approved_baseline';
      ELSIF prior_release.data_cutoff_utc >= cutoff THEN
        new_status := 'blocked';
        new_reasons := jsonb_build_array('release_cutoff_not_advanced');
      ELSIF prior_release.source_change_sequence > change_sequence_value THEN
        new_status := 'blocked';
        new_reasons := jsonb_build_array('release_source_watermark_regressed');
      ELSIF prior_release.protected_report->'source_tree_context' IS DISTINCT FROM candidate_report->'source_tree_context' THEN
        new_status := 'blocked';
        new_reasons := jsonb_build_array('release_source_tree_changed');
      ELSE
        pair_result := app_private.assess_management_original_region_week_v2_pair_release(
          prior_release.protected_report, candidate_report
        );
        new_status := pair_result->>'result_status';
        new_reasons := pair_result->'reason_codes';
        shared_period_count := (pair_result->>'shared_period_count')::integer;
        assessed_cell_count := (pair_result->>'assessed_cell_count')::integer;
      END IF;
    END IF;
  END IF;

  IF new_status = 'blocked' THEN
    candidate_report := NULL;
  ELSE
    new_snapshot_id := gen_random_uuid();
  END IF;
  receipt := jsonb_build_object(
    'release_contract_id', 'management_original_region_week_v2_release',
    'release_request_id', requested_release_request_id,
    'project_id', requested_project_id,
    'report_id', 'contact_sessions_by_original_region_two_periods',
    'report_version', 2,
    'query_fingerprint', fingerprint,
    'reporting_time_zone_version_number', time_zone_version.version_number,
    'reporting_time_zone', time_zone_version.reporting_time_zone,
    'source_tree_version', source_tree_version,
    'source_content_fingerprint', source_content_fingerprint,
    'source_change_sequence', change_sequence_value,
    'shared_period_count', shared_period_count,
    'assessed_cell_count', assessed_cell_count,
    'data_cutoff_utc', to_char(cutoff AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'released_snapshot_id', new_snapshot_id,
    'compared_snapshot_id', prior_release.snapshot_id,
    'result_status', new_status,
    'reason_codes', new_reasons
  );

  INSERT INTO app_private.management_report_release_request_claims(release_request_id, release_family_id)
  VALUES (requested_release_request_id, claim_family);
  INSERT INTO app_private.management_original_region_week_v2_releases (
    release_request_id, requested_by_app_user_id, organization_workspace_id,
    organization_membership_id, project_membership_id, capability_grant_id, project_id,
    reporting_time_zone_version_number, reporting_time_zone, data_cutoff_utc,
    source_change_sequence, snapshot_id, prior_snapshot_id, protected_report,
    result_status, reason_codes, result_document
  ) VALUES (
    requested_release_request_id, requested_app_user_id, (authorization_evidence->>'organization_workspace_id')::uuid,
    (authorization_evidence->>'organization_membership_id')::uuid, (authorization_evidence->>'project_membership_id')::uuid,
    (authorization_evidence->>'capability_grant_id')::uuid, requested_project_id,
    time_zone_version.version_number, time_zone_version.reporting_time_zone, cutoff,
    change_sequence_value, new_snapshot_id, prior_release.snapshot_id, candidate_report,
    new_status, new_reasons, receipt
  );
  RETURN receipt;
END
$function$;

REVOKE ALL ON FUNCTION
  app_private.validate_management_original_region_week_v2_document(jsonb),
  app_private.assess_management_original_region_week_v2_pair_release(jsonb,jsonb),
  app_private.release_management_original_region_week_v2(uuid,uuid,uuid)
FROM PUBLIC, tongxingzhe_runtime;

DO $owner$
DECLARE
  region_owner name;
  purge_owner oid;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT region_owner FROM pg_proc
  WHERE oid = 'app_private.release_management_channel_week_v2(uuid,uuid,uuid)'::regprocedure;

  IF NOT has_function_privilege(region_owner,
    'app_private.execute_management_original_region_contact_session_report_v2(uuid,timestamptz)', 'EXECUTE') THEN
    RAISE EXCEPTION '0172 trusted release owner cannot execute the original-region calendar v2 calculator';
  END IF;

  EXECUTE format('ALTER TABLE app_private.management_original_region_week_v2_releases OWNER TO %I', region_owner);
  EXECUTE format('ALTER FUNCTION app_private.validate_management_original_region_week_v2_document(jsonb) OWNER TO %I', region_owner);
  EXECUTE format('ALTER FUNCTION app_private.assess_management_original_region_week_v2_pair_release(jsonb,jsonb) OWNER TO %I', region_owner);
  EXECUTE format('ALTER FUNCTION app_private.release_management_original_region_week_v2(uuid,uuid,uuid) OWNER TO %I', region_owner);

  SELECT proowner INTO STRICT purge_owner FROM pg_proc
    WHERE oid = 'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure;
  IF NOT has_table_privilege(purge_owner, 'app_private.management_original_region_week_v2_releases', 'SELECT')
    OR NOT has_table_privilege(purge_owner, 'app_private.management_original_region_week_v2_releases', 'UPDATE')
    OR NOT has_table_privilege(purge_owner, 'app_private.management_original_region_week_v2_releases', 'DELETE') THEN
    RAISE EXCEPTION '0172 organization purge owner cannot clear the original-region calendar v2 archive';
  END IF;
END
$owner$;

-- Slice 0172: wire original-region week v2 release rows into the organization purge
-- transaction. This tail preserves the existing collector/finalizer definitions
-- and adds only the fixed family, relation, and project-scoped predicate.

DO $purge_family$
DECLARE
  original pg_constraint%ROWTYPE;
  definition text;
  family_anchor text := $anchor$'management-follow-up-consent-opt-in-request'::text$anchor$;
  family_extension text := $extension$'original_region_management_report_week_v2_release'::text, $extension$;
BEGIN
  SELECT * INTO STRICT original FROM pg_constraint
    WHERE conrelid = 'app_private.organization_purge_request_tombstones'::regclass
      AND conname = 'organization_purge_request_tombstones_claim_family_check';
  definition := pg_get_constraintdef(original.oid);
  IF length(definition) - length(replace(definition, family_anchor, '')) <> length(family_anchor)
    OR position('original_region_management_report_week_v2_release' IN definition) <> 0 THEN
    RAISE EXCEPTION '0172 organization purge family anchor unavailable';
  END IF;
  ALTER TABLE app_private.organization_purge_request_tombstones
    DROP CONSTRAINT organization_purge_request_tombstones_claim_family_check;
  EXECUTE 'ALTER TABLE app_private.organization_purge_request_tombstones ADD CONSTRAINT '
    || 'organization_purge_request_tombstones_claim_family_check '
    || replace(definition, family_anchor, family_extension || family_anchor);
END
$purge_family$;

DO $release_claim_family$
DECLARE
  original pg_constraint%ROWTYPE;
  definition text;
  family_anchor text := $anchor$'follow_up_consent_ratio_management_report_snapshot_release'$anchor$;
  family_extension text := $extension$'original_region_management_report_week_v2_release', $extension$;
BEGIN
  SELECT * INTO STRICT original FROM pg_constraint
    WHERE conrelid = 'app_private.management_report_release_request_claims'::regclass
      AND conname = 'management_report_release_request_claims_family_check';
  definition := pg_get_constraintdef(original.oid);
  IF length(definition) - length(replace(definition, family_anchor, '')) <> length(family_anchor)
    OR position('original_region_management_report_week_v2_release' IN definition) <> 0 THEN
    RAISE EXCEPTION '0172 shared release claim family anchor unavailable';
  END IF;
  ALTER TABLE app_private.management_report_release_request_claims
    DROP CONSTRAINT management_report_release_request_claims_family_check;
  EXECUTE 'ALTER TABLE app_private.management_report_release_request_claims ADD CONSTRAINT '
    || 'management_report_release_request_claims_family_check '
    || replace(definition, family_anchor, family_extension || family_anchor);
END
$release_claim_family$;

-- The common request namespace remains closed after either store is purged.
DO $purge_tombstone_lookup$
DECLARE
  original pg_proc%ROWTYPE;
  definition text;
  family_anchor text := $anchor$    'original_region_management_report_snapshot_release',$anchor$;
  family_extension text := $extension$    'original_region_management_report_week_v2_release',$extension$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc
    WHERE oid = 'app_private.organization_purge_request_completed_v1(text,uuid)'::regprocedure;
  definition := pg_get_functiondef(original.oid);
  IF length(definition) - length(replace(definition, family_anchor, '')) <> 2 * length(family_anchor)
    OR position('original_region_management_report_week_v2_release' IN original.prosrc) <> 0 THEN
    RAISE EXCEPTION '0172 organization purge tombstone lookup anchors changed';
  END IF;
  EXECUTE replace(definition, family_anchor, family_extension || E'\n' || family_anchor);
  IF NOT EXISTS (SELECT 1 FROM pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = replace(original.prosrc, family_anchor, family_extension || E'\n' || family_anchor)) THEN
    RAISE EXCEPTION '0172 organization purge tombstone lookup metadata or implementation drift';
  END IF;
END
$purge_tombstone_lookup$;

DO $purge_collector$
DECLARE
  original pg_proc%ROWTYPE;
  definition text;
  collector_anchor text := $anchor$  SELECT 13, 'management-follow-up-consent-opt-in-request', 'management-follow-up-consent-opt-in-request', request_id FROM app_private.management_follow_up_consent_opt_in_versions
  WHERE project_id IN (SELECT project_id FROM app_data.projects WHERE workspace_id=requested_workspace_id)$anchor$;
  collector_extension text := $extension$
  UNION
  SELECT 10, 'management-report-release-request', 'original_region_management_report_week_v2_release', release_request_id FROM app_private.management_original_region_week_v2_releases
  WHERE project_id IN (SELECT project_id FROM app_data.projects WHERE workspace_id=requested_workspace_id)$extension$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc
    WHERE oid = 'app_private.organization_purge_requests_v1(uuid)'::regprocedure;
  definition := pg_get_functiondef(original.oid);
  IF length(definition) - length(replace(definition, collector_anchor, '')) <> length(collector_anchor)
    OR position('original_region_management_report_week_v2_release' IN original.prosrc) <> 0 THEN
    RAISE EXCEPTION '0172 organization purge collector anchor unavailable';
  END IF;
  EXECUTE replace(definition, collector_anchor, collector_anchor || collector_extension);
  IF NOT EXISTS (SELECT 1 FROM pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND replace(changed.prosrc, collector_extension, '') = original.prosrc) THEN
    RAISE EXCEPTION '0172 organization purge collector metadata or implementation drift';
  END IF;
END
$purge_collector$;

DO $purge_finalizer$
DECLARE
  original pg_proc%ROWTYPE;
  definition text;
  relation_anchor text := $anchor$  relation_list text[] := ARRAY[
$anchor$;
  relation_extension text := $extension$    'app_private.management_original_region_week_v2_releases',
$extension$;
  scope_anchor text := $anchor$  scope_predicates text[] := ARRAY[
$anchor$;
  scope_extension text := $extension$    't.project_id = ANY($2)',
$extension$;
  claim_scope_anchor text := $anchor$ OR EXISTS (SELECT 1 FROM app_private.management_interest_week_v2_releases a WHERE a.release_request_id=t.release_request_id AND a.project_id=ANY($2))$anchor$;
  claim_scope_extension text := $extension$ OR EXISTS (SELECT 1 FROM app_private.management_original_region_week_v2_releases a WHERE a.release_request_id=t.release_request_id AND a.project_id=ANY($2))$extension$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc
    WHERE oid = 'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure;
  definition := pg_get_functiondef(original.oid);
  IF length(definition) - length(replace(definition, relation_anchor, '')) <> length(relation_anchor)
    OR length(definition) - length(replace(definition, scope_anchor, '')) <> length(scope_anchor)
    OR length(definition) - length(replace(definition, claim_scope_anchor, '')) <> length(claim_scope_anchor)
      OR position('management_original_region_week_v2_releases' IN original.prosrc) <> 0 THEN
    RAISE EXCEPTION '0172 organization purge finalizer anchor unavailable';
  END IF;
  definition := replace(definition, relation_anchor, relation_anchor || relation_extension);
  definition := replace(definition, scope_anchor, scope_anchor || scope_extension);
  definition := replace(definition, claim_scope_anchor, claim_scope_anchor || claim_scope_extension);
  EXECUTE definition;
  IF NOT EXISTS (SELECT 1 FROM pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = replace(replace(replace(original.prosrc,
        relation_anchor, relation_anchor || relation_extension), scope_anchor, scope_anchor || scope_extension),
        claim_scope_anchor, claim_scope_anchor || claim_scope_extension)) THEN
    RAISE EXCEPTION '0172 organization purge finalizer metadata or implementation drift';
  END IF;
END
$purge_finalizer$;
