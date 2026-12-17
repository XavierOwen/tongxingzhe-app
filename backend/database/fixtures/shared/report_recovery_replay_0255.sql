-- Called after the five real baseline releases and before the 0237 expiry arm.
DO $recovery$
DECLARE
  p record; f record; requested record; restored record;
  actual jsonb; document jsonb; saved jsonb; claims jsonb;
  first_cycle uuid:=gen_random_uuid(); restore_id uuid:=gen_random_uuid();
  actor uuid; project uuid;
BEGIN
  SELECT * INTO STRICT p FROM proof;
  actor:=(p.context->>'actor')::uuid;
  project:=(p.context->>'project')::uuid;
  SELECT jsonb_agg(to_jsonb(c) ORDER BY c.release_request_id) INTO claims
  FROM app_private.management_report_release_request_claims c
  JOIN families_0237 family_row ON family_row.release_id=c.release_request_id;
  IF jsonb_array_length(claims) IS DISTINCT FROM 5 THEN RAISE EXCEPTION '0255 missing release claims'; END IF;
  SELECT * INTO STRICT requested FROM app_private.request_account_deletion_v1(actor,first_cycle);
  IF requested.deletion_request_id IS DISTINCT FROM first_cycle
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=actor AND status='deletion_pending')
    OR clock_timestamp()<requested.effective_at_utc OR clock_timestamp()>=requested.purge_after_utc
  THEN RAISE EXCEPTION '0255 missing recoverable pending cycle'; END IF;

  saved:=pg_temp.fixture_database_state();
  FOR f IN SELECT * FROM families_0237 JOIN original_release USING(family) LOOP
    EXECUTE format('SELECT to_jsonb(r) FROM app_private.%I r WHERE release_request_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO STRICT actual USING f.release_id;
    IF actual IS DISTINCT FROM f.document THEN RAISE EXCEPTION '0255 % pending release changed',f.family; END IF;
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||f.family||'_week_v2')
        INTO document USING f.release_id,actor,project;
      RAISE EXCEPTION '0255 % replay authorized pending account',f.family;
    EXCEPTION WHEN insufficient_privilege THEN
      IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF;
    END;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0255 pending replay changed rows'; END IF;

  SELECT * INTO STRICT restored FROM app_private.restore_account_v1(actor,restore_id,first_cycle);
  IF restored.deletion_request_id IS DISTINCT FROM first_cycle
    OR restored.restored_at_utc<requested.effective_at_utc
    OR restored.restored_at_utc>=requested.purge_after_utc
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=actor AND status='active')
  THEN RAISE EXCEPTION '0255 account not restored in recovery window'; END IF;

  IF claims IS DISTINCT FROM (
    SELECT jsonb_agg(to_jsonb(c) ORDER BY c.release_request_id)
    FROM app_private.management_report_release_request_claims c
    JOIN families_0237 family_row ON family_row.release_id=c.release_request_id
  ) THEN RAISE EXCEPTION '0255 release claims changed'; END IF;

  -- The release row contains the frozen protected_report and result_document.
  -- Compare the entire row, then verify exact replay without any database writes.
  saved:=pg_temp.fixture_database_state();
  FOR f IN SELECT * FROM families_0237 JOIN original_release USING(family) LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||f.family||'_week_v2')
      INTO STRICT document USING f.release_id,actor,project;
    EXECUTE format('SELECT to_jsonb(r) FROM app_private.%I r WHERE release_request_id=$1',
      'management_'||f.family||'_week_v2_releases') INTO STRICT actual USING f.release_id;
    IF document IS DISTINCT FROM f.receipt OR actual IS DISTINCT FROM f.document
      OR actual->'protected_report' IS DISTINCT FROM f.document->'protected_report'
      OR actual->'result_document' IS DISTINCT FROM f.receipt
    THEN RAISE EXCEPTION '0255 % restored release or frozen copy changed',f.family; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0255 restored release replay changed rows'; END IF;
END
$recovery$;
