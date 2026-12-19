-- Candidate columns and exact synthetic row permissions exist only here.
SAVEPOINT transition_0275;
ALTER TABLE app_data.organization_memberships
  ADD COLUMN deleted_author_key uuid, ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1
    AND (deleted_author_key IS NULL OR inactive_from_utc IS NOT NULL)),
  ADD UNIQUE (organization_workspace_id,organization_membership_id,deleted_author_key);

DO $columns$
DECLARE h record; queries text[]:='{}';
BEGIN
  FOR h IN TABLE history_relations_0275 LOOP
    EXECUTE format('ALTER TABLE %s ADD COLUMN deleted_author_key uuid, ALTER COLUMN %I DROP NOT NULL,
      ADD CHECK (num_nonnulls(%I,deleted_author_key)=1)',h.relation,h.actor_column,h.actor_column);
    IF h.kind IN ('attempt','replacement') THEN
      EXECUTE format('ALTER TABLE %s ADD FOREIGN KEY (organization_workspace_id,organization_membership_id,deleted_author_key)
        REFERENCES app_data.organization_memberships(organization_workspace_id,organization_membership_id,deleted_author_key)',h.relation);
    END IF;
    queries:=array_append(queries,format('SELECT %L::text AS kind,%L::text AS family,
      t.tableoid AS relation_id,t.%I AS row_id,t.ctid AS row_version,t.%I AS actor_id,t.deleted_author_key,
      p.workspace_id,t.project_id,to_jsonb(t) AS document FROM %s t JOIN app_data.projects p USING(project_id)',
      h.kind,h.family,h.id_column,h.actor_column,h.relation));
  END LOOP;
  EXECUTE 'CREATE TEMP VIEW history_0275 AS '||array_to_string(queries,' UNION ALL ');
END
$columns$;

CREATE TEMP TABLE changes_0275(relation oid,row_id uuid,author_key uuid NOT NULL,PRIMARY KEY(relation,row_id)) ON COMMIT DROP;
DO $guards$
DECLARE guard regprocedure; original text; branch text;
BEGIN
  FOREACH guard IN ARRAY ARRAY['app_private.protect_membership_history_v1()'::regprocedure,
    'app_private.reject_management_report_history_mutation()'::regprocedure,
    'app_private.reject_management_current_city_report_release_mutation()'::regprocedure] LOOP
    original:=pg_get_functiondef(guard);
    branch:=$rule$
  IF TG_OP='UPDATE' THEN
    IF coalesce(to_jsonb(OLD)->>'app_user_id',to_jsonb(OLD)->>'created_by_app_user_id',to_jsonb(OLD)->>'requested_by_app_user_id') IS NOT NULL
      AND coalesce(to_jsonb(NEW)->>'app_user_id',to_jsonb(NEW)->>'created_by_app_user_id',to_jsonb(NEW)->>'requested_by_app_user_id') IS NULL
      AND to_jsonb(OLD)->>'deleted_author_key' IS NULL
      AND (to_jsonb(OLD)-'app_user_id'-'created_by_app_user_id'-'requested_by_app_user_id'-'deleted_author_key')=
          (to_jsonb(NEW)-'app_user_id'-'created_by_app_user_id'-'requested_by_app_user_id'-'deleted_author_key')
      AND EXISTS (SELECT FROM pg_temp.changes_0275 x WHERE x.relation=TG_RELID AND x.row_id=
        coalesce(to_jsonb(OLD)->>'organization_membership_id',to_jsonb(OLD)->>'snapshot_id',to_jsonb(OLD)->>'release_request_id',
          to_jsonb(OLD)->>'replacement_request_id')::uuid AND x.author_key=(to_jsonb(NEW)->>'deleted_author_key')::uuid)
    THEN RETURN NEW; END IF;
  END IF;
$rule$;
    -- The auth tables contain organization_membership_id as a reference, not
    -- the report row's own primary key. Only the actual membership guard
    -- uses that ID. Each report has exactly one of the other primary keys.
    IF guard<>'app_private.protect_membership_history_v1()'::regprocedure THEN
      branch:=replace(branch,'to_jsonb(OLD)->>''organization_membership_id'',','');
    END IF;
    IF length(original)-length(replace(original,E'\nBEGIN\n',''))<>7 THEN RAISE EXCEPTION '0275 guard drift: %',guard; END IF;
    EXECUTE replace(original,E'\nBEGIN\n',E'\nBEGIN\n'||branch);
  END LOOP;
END
$guards$;

-- Only attempts and replacement declarations carry the actual authorization.
CREATE TEMP VIEW authorization_0275 AS
SELECT h.*,m.app_user_id AS member_actor,pm_owner.app_user_id AS project_actor,g_owner.app_user_id AS grant_actor,
  ((h.document->>'organization_workspace_id')::uuid=h.workspace_id AND m.organization_workspace_id=h.workspace_id
    AND pm.organization_membership_id=m.organization_membership_id AND pm.project_id=h.project_id
    AND g.project_membership_id=pm.project_membership_id AND g.capability_id='release_management_reports'
    AND h.document->>'capability_id'=g.capability_id AND (m.app_user_id,m.deleted_author_key) IS NOT DISTINCT FROM (h.actor_id,h.deleted_author_key)
    AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> (h.document->>'authorization_reference_at_utc')::timestamptz
    AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> (h.document->>'authorization_reference_at_utc')::timestamptz
    AND tstzrange(g.active_from_utc,g.inactive_from_utc,'[)') @> (h.document->>'authorization_reference_at_utc')::timestamptz
    AND CASE WHEN h.kind='attempt' THEN c.release_family_id=
      (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_release'
    WHEN h.family='channel' THEN true
    ELSE c.release_family_id=(CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_replacement' END) AS valid_source,
  (m.inactive_from_utc<=now() AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()) AS ended
FROM history_0275 h
LEFT JOIN app_data.organization_memberships m ON m.organization_membership_id=(h.document->>'organization_membership_id')::uuid
LEFT JOIN app_data.project_memberships pm ON pm.project_membership_id=(h.document->>'project_membership_id')::uuid
LEFT JOIN app_data.organization_memberships pm_owner ON pm_owner.organization_membership_id=pm.organization_membership_id
LEFT JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=(h.document->>'capability_grant_id')::uuid
LEFT JOIN app_data.project_memberships g_pm ON g_pm.project_membership_id=g.project_membership_id
LEFT JOIN app_data.organization_memberships g_owner ON g_owner.organization_membership_id=g_pm.organization_membership_id
LEFT JOIN app_private.management_report_release_request_claims c ON c.release_request_id=h.row_id
WHERE h.kind IN ('attempt','replacement');

-- The snapshot has no member ID. Require the actual successful release
-- pointing to it, with its independent request, project and provenance.
-- Join on either real key, so a mismatched pointer cannot hide the row.
CREATE TEMP VIEW snapshots_with_source_0275 AS
SELECT h.*,a.relation_id AS attempt_relation,a.row_id AS attempt_id,a.actor_id AS attempt_actor,
  a.member_actor,a.project_actor,a.grant_actor,
  (a.valid_source AND a.row_id=(h.document->>'release_request_id')::uuid
    AND (a.document->>'released_snapshot_id')::uuid=h.row_id AND a.project_id=h.project_id
    AND (a.actor_id,a.deleted_author_key) IS NOT DISTINCT FROM (h.actor_id,h.deleted_author_key)
    AND a.document->>'result_status' IN ('approved_baseline','approved') AND a.document->'reason_codes'='[]'::jsonb
    AND a.document->>'report_id'=h.document->>'report_id' AND a.document->>'report_version'=h.document->>'report_version'
    AND a.document->>'release_lineage_id'=h.document->>'release_lineage_id' AND a.document->>'query_fingerprint'=h.document->>'query_fingerprint'
    AND a.document->>'reporting_time_zone'=h.document->>'reporting_time_zone' AND a.document->>'data_cutoff_utc'=h.document->>'data_cutoff_utc'
    AND a.document->>'compared_snapshot_id' IS NOT DISTINCT FROM h.document->>'previous_snapshot_id'
    AND (NOT (a.document ? 'source_change_sequence') OR a.document->'source_change_sequence'=h.document->'source_change_sequence')) AS valid_source
FROM history_0275 h LEFT JOIN authorization_0275 a ON a.kind='attempt'
  AND (a.row_id=(h.document->>'release_request_id')::uuid OR (a.document->>'released_snapshot_id')::uuid=h.row_id)
WHERE h.kind='snapshot';

-- Channel's legacy attempt is only attributable in this experiment when
-- the trusted v2 row explicitly delegated that same request.
CREATE TEMP VIEW delegated_with_source_0275 AS
SELECT h.*,a.relation_id AS attempt_relation,a.row_id AS attempt_id,a.actor_id AS attempt_actor,
  a.member_actor,a.project_actor,a.grant_actor,
  (a.valid_source AND a.row_id=h.row_id AND (a.document->>'delegated_release_request_id')::uuid=h.row_id
    AND a.project_id=h.project_id AND (a.actor_id,a.deleted_author_key) IS NOT DISTINCT FROM (h.actor_id,h.deleted_author_key)
    AND a.document->>'report_id'=h.document->>'report_id' AND a.document->>'report_version'=h.document->>'report_version'
    AND a.document->>'release_lineage_id'=h.document->>'release_lineage_id' AND a.document->>'query_fingerprint'=h.document->>'query_fingerprint'
    AND a.document->>'reporting_time_zone'=h.document->>'reporting_time_zone' AND a.document->>'data_cutoff_utc'=h.document->>'data_cutoff_utc'
    AND a.document->>'compared_snapshot_id' IS NOT DISTINCT FROM h.document->>'compared_snapshot_id'
    AND a.document->>'released_snapshot_id' IS NOT DISTINCT FROM h.document->>'released_snapshot_id'
    AND a.document->>'result_status'=h.document->>'result_status' AND a.document->'reason_codes'=h.document->'reason_codes') AS valid_source
FROM history_0275 h LEFT JOIN authorization_0275 a ON a.kind='attempt' AND a.family='channel'
  AND (a.row_id=h.row_id OR (a.document->>'delegated_release_request_id')::uuid=h.row_id)
WHERE h.kind='delegated';

CREATE TEMP VIEW replacement_sources_0275 AS
SELECT a.*,
  (a.valid_source AND lo.valid_source AND hi.valid_source AND lo.project_id=a.project_id AND hi.project_id=a.project_id
    AND lo.document->>'report_id'=a.document->>'report_id' AND hi.document->>'report_id'=a.document->>'report_id'
    AND lo.document->>'report_version'=a.document->>'report_version' AND hi.document->>'report_version'=a.document->>'report_version'
    AND lo.document->>'release_lineage_id'=a.document->>'release_lineage_id' AND hi.document->>'release_lineage_id'=a.document->>'release_lineage_id'
    AND lo.document->>'query_fingerprint'=hi.document->>'query_fingerprint'
    AND lo.document->>'reporting_time_zone'=hi.document->>'reporting_time_zone'
    AND (lo.document->>'data_cutoff_utc')::timestamptz < (hi.document->>'data_cutoff_utc')::timestamptz
    AND (lo.document->>'released_at_utc')::timestamptz < (hi.document->>'released_at_utc')::timestamptz) AS valid_pair,
  lo.actor_id AS superseded_actor,hi.actor_id AS replacement_actor,
  lo.deleted_author_key AS superseded_key,hi.deleted_author_key AS replacement_key
FROM authorization_0275 a LEFT JOIN snapshots_with_source_0275 lo ON lo.row_id=(a.document->>'superseded_snapshot_id')::uuid
LEFT JOIN snapshots_with_source_0275 hi ON hi.row_id=(a.document->>'replacement_snapshot_id')::uuid
WHERE a.kind='replacement';

CREATE FUNCTION pg_temp.unlink_legacy_publisher_0275(actor uuid,cycle_id uuid) RETURNS integer LANGUAGE plpgsql AS $transition$
DECLARE relation_row record; total integer; affected integer;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle_id);
  IF NOT EXISTS (
    SELECT FROM scope_0275 s JOIN app_private.account_membership_end_completions_v1 m ON m.deletion_request_id=s.cycle
    JOIN app_private.personal_workspace_purge_completions_v1 w USING(deletion_request_id)
    JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
    WHERE s.actor_id=actor AND s.cycle=cycle_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor AND (inactive_from_utc IS NULL OR inactive_from_utc>now()))
  THEN RAISE EXCEPTION '0275 requires completed expiry'; END IF;

  IF EXISTS (SELECT FROM authorization_0275 a WHERE actor IN (a.actor_id,a.member_actor,a.project_actor,a.grant_actor)
      AND (a.valid_source AND a.ended) IS NOT TRUE)
    OR EXISTS (SELECT FROM snapshots_with_source_0275 s WHERE actor IN (s.actor_id,s.attempt_actor,s.member_actor,s.project_actor,s.grant_actor)
      AND s.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM delegated_with_source_0275 l WHERE actor IN (l.actor_id,l.attempt_actor,l.member_actor,l.project_actor,l.grant_actor)
      AND l.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM replacement_sources_0275 r WHERE actor IN (r.actor_id,r.member_actor,r.project_actor,r.grant_actor,r.superseded_actor,r.replacement_actor)
      AND r.valid_pair IS NOT TRUE)
    OR EXISTS (SELECT FROM authorization_0275 a WHERE a.kind='attempt' AND a.actor_id=actor
      AND a.document->>'result_status' IN ('approved_baseline','approved')
      AND NOT EXISTS (SELECT FROM snapshots_with_source_0275 s WHERE s.attempt_relation=a.relation_id AND s.attempt_id=a.row_id AND s.valid_source))
    OR EXISTS (SELECT FROM authorization_0275 a WHERE a.family='channel' AND a.kind='attempt' AND a.actor_id=actor
      AND a.document->>'delegated_release_request_id' IS NOT NULL
      AND NOT EXISTS (SELECT FROM delegated_with_source_0275 l WHERE l.attempt_relation=a.relation_id AND l.attempt_id=a.row_id AND l.valid_source))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0275 inconsistent legacy report source'; END IF;
  IF NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor) THEN RETURN 0; END IF;

  WITH keys AS MATERIALIZED (
    SELECT organization_workspace_id,gen_random_uuid() AS author_key
    FROM app_data.organization_memberships WHERE app_user_id=actor GROUP BY organization_workspace_id
  )
  INSERT INTO changes_0275
  SELECT m.tableoid,m.organization_membership_id,k.author_key
    FROM app_data.organization_memberships m JOIN keys k USING(organization_workspace_id) WHERE m.app_user_id=actor
  UNION ALL SELECT h.relation_id,h.row_id,k.author_key
    FROM history_0275 h JOIN keys k ON k.organization_workspace_id=h.workspace_id WHERE h.actor_id=actor;

  UPDATE app_data.organization_memberships m SET app_user_id=NULL,deleted_author_key=x.author_key
  FROM changes_0275 x WHERE x.relation=m.tableoid AND x.row_id=m.organization_membership_id AND m.app_user_id=actor;
  GET DIAGNOSTICS total=ROW_COUNT;
  FOR relation_row IN SELECT * FROM history_relations_0275 ORDER BY kind,relation::text LOOP
    EXECUTE format('UPDATE %s r SET %I=NULL,deleted_author_key=x.author_key
      FROM changes_0275 x WHERE x.relation=r.tableoid AND x.row_id=r.%I AND r.%I=$1',
      relation_row.relation,relation_row.actor_column,relation_row.id_column,relation_row.actor_column) USING actor;
    GET DIAGNOSTICS affected=ROW_COUNT;
    total:=total+affected;
  END LOOP;
  IF total<>(SELECT count(*) FROM changes_0275)
    OR EXISTS (SELECT FROM history_0275 a JOIN changes_0275 x ON x.relation=a.relation_id AND x.row_id=a.row_id
      WHERE a.actor_id IS NOT NULL OR a.deleted_author_key IS DISTINCT FROM x.author_key)
    OR EXISTS (SELECT FROM authorization_0275 a WHERE a.deleted_author_key IS NOT NULL AND (a.valid_source AND a.ended) IS NOT TRUE)
    OR EXISTS (SELECT FROM snapshots_with_source_0275 s WHERE s.deleted_author_key IS NOT NULL AND s.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM delegated_with_source_0275 d WHERE d.deleted_author_key IS NOT NULL AND d.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM replacement_sources_0275 r WHERE (r.deleted_author_key IS NOT NULL OR r.superseded_key IS NOT NULL OR r.replacement_key IS NOT NULL)
      AND r.valid_pair IS NOT TRUE)
  THEN RAISE EXCEPTION '0275 incomplete historical transition'; END IF;
  DELETE FROM changes_0275;
  RETURN total;
END
$transition$;
