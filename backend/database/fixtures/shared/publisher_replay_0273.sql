\set ON_ERROR_STOP on
-- An authorized successor must not own someone else's request. This control
-- exercises the real functions *before* simulating a null-safe comparison.
CREATE FUNCTION pg_temp.check_replay_0273(expect_conflict boolean) RETURNS void
LANGUAGE plpgsql AS $replay$
DECLARE r record; result jsonb; saved jsonb:=pg_temp.fixture_database_state(); checked integer:=0;
BEGIN
  FOR r IN SELECT q.*,s.owner_id,b.document->'result_document' AS receipt
    FROM requests_0273 q JOIN scope_0273 s USING(project_id)
    JOIN releases_before_0273 b ON b.release_request_id=q.request_id
  LOOP
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||r.family||'_week_v2')
        INTO STRICT result USING r.request_id,r.owner_id,r.project_id;
      IF (r.n<>3 AND expect_conflict) OR result IS DISTINCT FROM r.receipt
      THEN RAISE EXCEPTION '0273 unexpected replay % / %',r.n,r.family; END IF;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF r.n=3 OR NOT expect_conflict OR SQLERRM NOT LIKE '%calendar v2 release idempotency conflict' THEN RAISE; END IF;
    END;
    IF r.n<>3 THEN
      BEGIN
        EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||r.family||'_week_v2')
          USING r.request_id,r.app_user_id,r.project_id;
        RAISE EXCEPTION '0273 expired publisher reused request';
      EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF;
      END;
    END IF;
    checked:=checked+1;
  END LOOP;
  IF checked<>11 OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0273 incomplete replay or side effect'; END IF;
END
$replay$;
SELECT pg_temp.check_replay_0273(true);
DO $success$
DECLARE a record; saved jsonb; versions_before jsonb;
  changed_tables text[]:=ARRAY['app_data.organization_memberships']||ARRAY(SELECT relation::text FROM families_0273);
BEGIN
  FOR a IN SELECT * FROM publishers_0273 ORDER BY n LOOP
    IF pg_temp.unlink_publisher_0273(a.app_user_id,a.cycle)<>(CASE WHEN a.n=1 THEN 10 ELSE 2 END)
      OR EXISTS (TABLE changes_0273) THEN RAISE EXCEPTION '0273 wrong update scope'; END IF;
    saved:=pg_temp.fixture_database_state();
    IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0273)-changed_tables
      OR EXISTS (SELECT FROM members_before_0273 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
        WHERE CASE WHEN b.app_user_id IN (SELECT app_user_id FROM publishers_0273 WHERE n<=a.n)
          THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
            OR to_jsonb(m)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(b)-'app_user_id'-'deleted_author_key'
          ELSE to_jsonb(m) IS DISTINCT FROM to_jsonb(b) END)
      OR EXISTS (SELECT FROM releases_before_0273 b FULL JOIN releases_0273 r USING(release_request_id)
        WHERE CASE WHEN b.requested_by_app_user_id IN (SELECT app_user_id FROM publishers_0273 WHERE n<=a.n)
          THEN r.requested_by_app_user_id IS NOT NULL OR r.deleted_author_key IS NULL
            OR r.document-'requested_by_app_user_id'-'deleted_author_key' IS DISTINCT FROM b.document-'requested_by_app_user_id'-'deleted_author_key'
          ELSE r.document IS DISTINCT FROM b.document END)
      OR EXISTS (SELECT FROM sources_0273 WHERE valid_source IS NOT TRUE OR (deleted_author_key IS NOT NULL AND ended IS NOT TRUE))
    THEN RAISE EXCEPTION '0273 history changed outside publisher identity'; END IF;

    SELECT versions INTO STRICT versions_before FROM versions_0273;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    IF pg_temp.unlink_publisher_0273(a.app_user_id,a.cycle)<>0 THEN RAISE EXCEPTION '0273 replay updated rows'; END IF;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
      OR versions_before IS DISTINCT FROM (SELECT versions FROM versions_0273) OR EXISTS (TABLE changes_0273)
    THEN RAISE EXCEPTION '0273 replay changed facts or row versions'; END IF;
  END LOOP;
  IF (SELECT count(DISTINCT deleted_author_key) FROM releases_0273)<>3
    OR EXISTS (SELECT FROM members_before_0273 b JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE m.deleted_author_key IS NOT NULL GROUP BY b.app_user_id,b.organization_workspace_id
      HAVING count(DISTINCT m.deleted_author_key)<>1)
  THEN RAISE EXCEPTION '0273 unstable organization grouping'; END IF;
END
$success$;

SELECT pg_temp.check_replay_0273(false);
DO $candidate$
DECLARE f record; original text;
  anchor constant text:='existing_release.requested_by_app_user_id <> requested_app_user_id';
BEGIN
  FOR f IN TABLE families_0273 LOOP
    original:=pg_get_functiondef(f.writer);
    IF length(original)-length(replace(original,anchor,''))<>length(anchor)
    THEN RAISE EXCEPTION '0273 % replay comparison drift',f.family; END IF;
    EXECUTE replace(original,anchor,'existing_release.requested_by_app_user_id IS DISTINCT FROM requested_app_user_id');
  END LOOP;
END
$candidate$;
SELECT pg_temp.check_replay_0273(true);
