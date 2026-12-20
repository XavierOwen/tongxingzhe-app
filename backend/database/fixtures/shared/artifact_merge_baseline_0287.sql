DO $baseline$
DECLARE a record; b record; saved jsonb:=(SELECT state FROM facts_before_0287);
BEGIN
  SELECT * INTO STRICT a FROM scope_0287 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0287 WHERE label='control';
  IF (SELECT count(*) FROM artifact_rows_0278 WHERE actor_id=a.app_user_id)<>13
    OR (SELECT count(*) FROM artifact_rows_0278 WHERE actor_id=b.app_user_id)<>13
    OR EXISTS(SELECT FROM artifact_rows_0278 WHERE actor_id IN (a.app_user_id,b.app_user_id) AND valid_source IS NOT TRUE)
    OR EXISTS(SELECT FROM merges_0287 m JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 v USING(generation_id) WHERE g.valid_source IS NOT TRUE OR v.valid_source IS NOT TRUE)
    OR (SELECT count(*) FROM merges_0287 m JOIN import_0287 i USING(label)
      WHERE m.first_target=(i.created_targets->0->>'target_id')::uuid
        AND m.second_target=(i.created_targets->1->>'target_id')::uuid)<>2
  THEN RAISE EXCEPTION '0287 real joined artifact, generation or dispatch history invalid'; END IF;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0287 original expiry ignored joint dependencies';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0287 original expiry changed rows on refusal'; END IF;
END
$baseline$;
