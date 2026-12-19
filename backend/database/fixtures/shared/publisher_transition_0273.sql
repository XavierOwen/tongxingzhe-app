\set ON_ERROR_STOP on
-- Transactional DDL on disposable synthetic rows only. The original guard,
-- including all DELETE authorization, still runs for every other change.
SAVEPOINT transition_0273;
ALTER TABLE app_data.organization_memberships
  ADD COLUMN deleted_author_key uuid, ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1
    AND (deleted_author_key IS NULL OR inactive_from_utc IS NOT NULL)),
  ADD UNIQUE (organization_workspace_id,organization_membership_id,deleted_author_key);

DO $columns$
DECLARE f record; queries text[]:='{}';
BEGIN
  FOR f IN TABLE families_0273 LOOP
    EXECUTE format('ALTER TABLE %s ADD COLUMN deleted_author_key uuid,
      ALTER COLUMN requested_by_app_user_id DROP NOT NULL,
      ADD CHECK (num_nonnulls(requested_by_app_user_id,deleted_author_key)=1),
      ADD FOREIGN KEY (organization_workspace_id,organization_membership_id,deleted_author_key)
        REFERENCES app_data.organization_memberships(organization_workspace_id,organization_membership_id,deleted_author_key)',
      f.relation);
    queries:=array_append(queries,format('SELECT %L AS family,r.tableoid AS relation_id,r.ctid AS version_id,
      release_request_id,requested_by_app_user_id,deleted_author_key,organization_workspace_id,
      organization_membership_id,project_membership_id,capability_grant_id,project_id,
      data_cutoff_utc,to_jsonb(r) AS document FROM %s r',f.family,f.relation));
  END LOOP;
  EXECUTE 'CREATE TEMP VIEW releases_0273 AS '||array_to_string(queries,' UNION ALL ');
END
$columns$;

-- Per-row proofs exist only while one transition is running. Do not put
-- the old account and its new key in a receipt, manifest or audit event.
CREATE TEMP TABLE changes_0273(
  relation oid,row_id uuid,author_key uuid NOT NULL,PRIMARY KEY(relation,row_id)
) ON COMMIT DROP;

DO $guards$
DECLARE guard regprocedure; original text; branch text; actor_col text; id_col text;
BEGIN
  FOR guard,actor_col,id_col IN SELECT * FROM (VALUES
    ('app_private.protect_membership_history_v1()'::regprocedure,'app_user_id','organization_membership_id'),
    ('app_private.reject_management_report_history_mutation()'::regprocedure,'requested_by_app_user_id','release_request_id')
  ) rules(fn,actor_name,id_name) LOOP
    original:=pg_get_functiondef(guard);
    branch:=format($rule$
  IF TG_OP='UPDATE' THEN
    IF to_jsonb(OLD)->>%1$L IS NOT NULL AND to_jsonb(NEW)->>%1$L IS NULL
      AND to_jsonb(OLD)->>'deleted_author_key' IS NULL
      AND (to_jsonb(OLD)-%1$L-'deleted_author_key')=(to_jsonb(NEW)-%1$L-'deleted_author_key')
      AND EXISTS (SELECT FROM pg_temp.changes_0273 x WHERE x.relation=TG_RELID
        AND x.row_id=(to_jsonb(OLD)->>%2$L)::uuid AND x.author_key=(to_jsonb(NEW)->>'deleted_author_key')::uuid)
    THEN RETURN NEW; END IF;
  END IF;
$rule$,actor_col,id_col);
    IF length(original)-length(replace(original,E'\nBEGIN\n',''))<>7 THEN RAISE EXCEPTION '0273 guard drift'; END IF;
    EXECUTE replace(original,E'\nBEGIN\n',E'\nBEGIN\n'||branch);
  END LOOP;
END
$guards$;

-- Follow the membership ID, the project member and the grant independently.
-- A mislabeled row must be found even when its publisher column no longer
-- names the retiring user. Never infer an author just from project or time.
CREATE TEMP VIEW sources_0273 AS
SELECT r.*,m.app_user_id AS member_actor,pm_owner.app_user_id AS project_actor,
  grant_owner.app_user_id AS grant_actor,
  (m.organization_workspace_id=r.organization_workspace_id AND p.workspace_id=m.organization_workspace_id
    AND pm.organization_membership_id=m.organization_membership_id AND pm.project_id=p.project_id
    AND g.project_membership_id=pm.project_membership_id AND g.capability_id='release_management_reports'
    AND c.release_family_id=(CASE WHEN family='consent' THEN 'follow_up_consent_ratio' ELSE family END)
      ||'_management_report_week_v2_release'
    AND (m.app_user_id,m.deleted_author_key) IS NOT DISTINCT FROM (r.requested_by_app_user_id,r.deleted_author_key)
    AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> r.data_cutoff_utc
    AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> r.data_cutoff_utc
    AND tstzrange(g.active_from_utc,g.inactive_from_utc,'[)') @> r.data_cutoff_utc) AS valid_source,
  (m.inactive_from_utc<=now() AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()) AS ended
FROM releases_0273 r
LEFT JOIN app_private.management_report_release_request_claims c USING(release_request_id)
LEFT JOIN app_data.projects p ON p.project_id=r.project_id
LEFT JOIN app_data.organization_memberships m ON m.organization_membership_id=r.organization_membership_id
LEFT JOIN app_data.project_memberships pm ON pm.project_membership_id=r.project_membership_id
LEFT JOIN app_data.organization_memberships pm_owner ON pm_owner.organization_membership_id=pm.organization_membership_id
LEFT JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=r.capability_grant_id
LEFT JOIN app_data.project_memberships grant_pm ON grant_pm.project_membership_id=g.project_membership_id
LEFT JOIN app_data.organization_memberships grant_owner ON grant_owner.organization_membership_id=grant_pm.organization_membership_id;

CREATE FUNCTION pg_temp.unlink_publisher_0273(actor uuid,cycle_id uuid) RETURNS integer
LANGUAGE plpgsql AS $transition$
DECLARE f record; affected integer; total integer;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle_id);
  IF NOT EXISTS (SELECT FROM publishers_0273 a
    JOIN app_private.account_membership_end_completions_v1 m ON m.deletion_request_id=a.cycle
    JOIN app_private.personal_workspace_purge_completions_v1 w USING(deletion_request_id)
    JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
    WHERE a.app_user_id=actor AND a.cycle=cycle_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor
        AND (inactive_from_utc IS NULL OR inactive_from_utc>now()))
  THEN RAISE EXCEPTION '0273 requires completed expiry'; END IF;
  IF EXISTS (SELECT FROM sources_0273 WHERE actor IN (requested_by_app_user_id,member_actor,project_actor,grant_actor)
      AND (valid_source AND ended) IS NOT TRUE)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0273 inconsistent publisher'; END IF;
  IF NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=actor) THEN RETURN 0; END IF;

  WITH keys AS MATERIALIZED (
    SELECT organization_workspace_id,gen_random_uuid() AS author_key
    FROM app_data.organization_memberships WHERE app_user_id=actor GROUP BY organization_workspace_id
  )
  INSERT INTO changes_0273
  SELECT m.tableoid,m.organization_membership_id,k.author_key
    FROM app_data.organization_memberships m JOIN keys k USING(organization_workspace_id) WHERE m.app_user_id=actor
  UNION ALL SELECT r.relation_id,r.release_request_id,k.author_key
    FROM releases_0273 r JOIN keys k USING(organization_workspace_id) WHERE r.requested_by_app_user_id=actor;

  UPDATE app_data.organization_memberships m SET app_user_id=NULL,deleted_author_key=x.author_key
  FROM changes_0273 x WHERE x.relation=m.tableoid AND x.row_id=m.organization_membership_id AND m.app_user_id=actor;
  GET DIAGNOSTICS total=ROW_COUNT;
  FOR f IN SELECT * FROM families_0273 ORDER BY family LOOP
    EXECUTE format('UPDATE %s r SET requested_by_app_user_id=NULL,deleted_author_key=x.author_key
      FROM changes_0273 x WHERE x.relation=r.tableoid AND x.row_id=r.release_request_id AND r.requested_by_app_user_id=$1',f.relation)
      USING actor;
    GET DIAGNOSTICS affected=ROW_COUNT;
    total:=total+affected;
  END LOOP;
  IF total<>(SELECT count(*) FROM changes_0273)
    OR EXISTS (SELECT FROM sources_0273 s JOIN changes_0273 x ON x.relation=s.relation_id AND x.row_id=s.release_request_id
      WHERE (s.valid_source AND s.ended) IS NOT TRUE OR s.deleted_author_key IS DISTINCT FROM x.author_key)
  THEN RAISE EXCEPTION '0273 incomplete transition'; END IF;
  DELETE FROM changes_0273;
  RETURN total;
END
$transition$;
