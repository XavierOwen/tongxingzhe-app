CREATE FUNCTION pg_temp.check_other_replays_0276(expect_conflict boolean) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE s record; q record; result jsonb; saved jsonb:=pg_temp.fixture_database_state(); archived boolean;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT NOT EXISTS (SELECT FROM history_0275 WHERE actor_id=s.actor_id) INTO archived;
  FOR q IN TABLE week_requests_0276 LOOP
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||q.family||'_week_v2')
        INTO STRICT result USING q.request_id,s.owner_id,q.project_id;
      IF expect_conflict OR result IS DISTINCT FROM q.receipt THEN RAISE EXCEPTION '0276 unexpected week request replay'; END IF;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF NOT expect_conflict OR SQLERRM NOT LIKE '%calendar v2 release idempotency conflict' THEN RAISE; END IF;
    END;
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||q.family||'_week_v2') USING q.request_id,s.actor_id,q.project_id;
      RAISE EXCEPTION '0276 expired publisher reused week request';
    EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF; END;
  END LOOP;

  FOR q IN TABLE config_requests_0276 LOOP
    BEGIN
      IF q.kind='zone' THEN
        result:=app_private.configure_project_reporting_time_zone_v1(q.request_id,s.owner_id,q.project_id,q.expected_version,q.new_value,q.requested_at_utc);
        IF expect_conflict OR result->>'requested_by_app_user_id' IS NOT NULL
          OR result-'requested_by_app_user_id' IS DISTINCT FROM q.receipt-'requested_by_app_user_id'
        THEN RAISE EXCEPTION '0276 unexpected time-zone request replay'; END IF;
      ELSE
        result:=app_private.configure_management_follow_up_consent_opt_in_v1(
          s.owner_id,q.project_id,'follow_up_consent_ratio@1',q.request_id,q.expected_version,q.new_value::boolean);
        IF expect_conflict OR result IS DISTINCT FROM q.receipt THEN RAISE EXCEPTION '0276 unexpected opt-in request replay'; END IF;
      END IF;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF NOT expect_conflict OR SQLERRM NOT LIKE '%idempotency conflict' THEN RAISE; END IF;
    END;
    IF q.kind='opt_in' THEN
      BEGIN
        PERFORM app_private.configure_management_follow_up_consent_opt_in_v1(
          s.actor_id,q.project_id,'follow_up_consent_ratio@1',q.request_id,q.expected_version,q.new_value::boolean);
        RAISE EXCEPTION '0276 expired actor reused consent configuration';
      EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF; END;
    ELSE
      -- The old private time-zone writer checked exact replay before its
      -- active-account test. Preserve that observed boundary in the control.
      BEGIN
        result:=app_private.configure_project_reporting_time_zone_v1(q.request_id,s.actor_id,q.project_id,q.expected_version,q.new_value,q.requested_at_utc);
        IF archived AND expect_conflict THEN RAISE EXCEPTION '0276 archived time-zone request replayed by original account'; END IF;
        IF (NOT archived AND result IS DISTINCT FROM q.receipt)
          OR (archived AND (result->>'requested_by_app_user_id' IS NOT NULL OR (result-'requested_by_app_user_id') IS DISTINCT FROM (q.receipt-'requested_by_app_user_id')))
        THEN RAISE EXCEPTION '0276 original time-zone replay changed unexpected data'; END IF;
      EXCEPTION WHEN invalid_parameter_value THEN
        IF NOT (archived AND expect_conflict) OR SQLERRM<>'project reporting time zone idempotency conflict' THEN RAISE; END IF;
      END;
    END IF;
  END LOOP;

  -- Existing requests made by the continuing configuration owner still
  -- replay their own version, even after the other member's later edits.
  FOR q IN SELECT * FROM history_before_0275 WHERE actor_id=s.owner_id AND project_id IN (s.project_id,s.other_project_id) AND kind IN ('zone','opt_in') LOOP
    IF q.kind='zone' THEN
      result:=app_private.configure_project_reporting_time_zone_v1(q.row_id,s.owner_id,q.project_id,
        (q.document->>'expected_version')::int,q.document->>'reporting_time_zone',(q.document->>'requested_at_utc')::timestamptz);
      IF result IS DISTINCT FROM (SELECT document FROM zone_before_0276 WHERE project_id=q.project_id AND version_number=(q.document->>'version_number')::int)
      THEN RAISE EXCEPTION '0276 continuing time-zone receipt changed'; END IF;
    ELSE
      result:=app_private.configure_management_follow_up_consent_opt_in_v1(s.owner_id,q.project_id,'follow_up_consent_ratio@1',
        q.row_id,(q.document->>'expected_version')::int,(q.document->>'enabled')::boolean);
      IF result IS DISTINCT FROM app_private.management_follow_up_consent_opt_in_document_v1(q.project_id,(q.document->>'version_number')::int)
      THEN RAISE EXCEPTION '0276 continuing opt-in receipt changed'; END IF;
    END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0276 configuration/release replay changed state'; END IF;
END
$replay$;
