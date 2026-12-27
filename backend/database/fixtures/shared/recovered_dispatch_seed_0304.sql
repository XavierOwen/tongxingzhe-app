CREATE TEMP TABLE cycles_0304(old_cycle uuid,restore_request uuid,current_cycle uuid,old_request_receipt jsonb,
  restore_receipt jsonb,current_request_receipt jsonb,blocked_dispatch uuid);

DO $recover$
DECLARE a record; original record; request record; restored record; restore_replay record; new_request record; replayed_dispatch jsonb;
  restore_id uuid:=gen_random_uuid(); next_cycle uuid:=gen_random_uuid(); blocked uuid:=gen_random_uuid(); dispatch_id uuid;
  saved jsonb; versions jsonb; business jsonb; business_versions jsonb;
  lifecycle_tables constant text[]:=ARRAY['app_data.app_users','app_private.account_deletion_current',
    'app_private.account_deletion_request_claims','app_private.account_deletion_restore_claims','app_private.account_deletion_audit_events'];
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
  business:=pg_temp.fixture_database_state()-lifecycle_tables;
  business_versions:=pg_temp.row_versions_0290()-lifecycle_tables;
  SELECT * INTO STRICT request FROM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
  IF request.deletion_request_id IS DISTINCT FROM a.cycle
    OR request.purge_after_utc-request.effective_at_utc IS DISTINCT FROM interval '720 hours'
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
  THEN RAISE EXCEPTION '0304 actual first deletion request did not start its recovery window'; END IF;

  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  FOREACH dispatch_id IN ARRAY ARRAY[original.request_id,blocked] LOOP
    BEGIN
      PERFORM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,dispatch_id);
      RAISE EXCEPTION '0304 pending actor could dispatch or replay retention';
    EXCEPTION WHEN insufficient_privilege THEN
      IF SQLERRM<>'personal target expiry dispatch is forbidden' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    THEN RAISE EXCEPTION '0304 deletion-pending dispatch refusal wrote business or lifecycle rows'; END IF;
  END LOOP;

  SELECT * INTO STRICT restored FROM app_private.restore_account_v1(a.app_user_id,restore_id,a.cycle);
  IF restored.deletion_request_id IS DISTINCT FROM a.cycle
    OR restored.restored_at_utc<request.effective_at_utc OR restored.restored_at_utc>=request.purge_after_utc
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='active')
    OR business IS DISTINCT FROM (pg_temp.fixture_database_state()-lifecycle_tables)
    OR business_versions IS DISTINCT FROM (pg_temp.row_versions_0290()-lifecycle_tables)
  THEN RAISE EXCEPTION '0304 real pre-deadline restore changed retained business data'; END IF;
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT * INTO STRICT restore_replay FROM app_private.restore_account_v1(a.app_user_id,restore_id,a.cycle);
  IF restore_replay IS DISTINCT FROM restored OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0304 original restore replay wrote data'; END IF;

  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO replayed_dispatch
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,original.request_id) d;
  IF replayed_dispatch IS DISTINCT FROM original.result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0304 exact dispatch replay differed immediately after restore'; END IF;

  -- The unmodified 0300 helper also verifies replay after both real retries.
  PERFORM pg_temp.retry_partial_dispatch_0300();
  IF EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1
      WHERE (actor_app_user_id,request_id)=(a.app_user_id,blocked))
  THEN RAISE EXCEPTION '0304 refused retry unexpectedly acquired a parent receipt'; END IF;

  business:=pg_temp.fixture_database_state()-lifecycle_tables;
  business_versions:=pg_temp.row_versions_0290()-lifecycle_tables;
  SELECT * INTO STRICT new_request FROM app_private.request_account_deletion_v1(a.app_user_id,next_cycle);
  IF (new_request.deletion_request_id<>a.cycle AND new_request.deletion_request_id=next_cycle AND new_request.effective_at_utc>restored.restored_at_utc
      AND new_request.purge_after_utc-new_request.effective_at_utc=interval '720 hours') IS NOT TRUE
    OR business IS DISTINCT FROM (pg_temp.fixture_database_state()-lifecycle_tables)
    OR business_versions IS DISTINCT FROM (pg_temp.row_versions_0290()-lifecycle_tables)
  THEN RAISE EXCEPTION '0304 current deletion cycle did not follow restore and terminal retries without touching their data'; END IF;
  INSERT INTO cycles_0304 VALUES(a.cycle,restore_id,next_cycle,to_jsonb(request),to_jsonb(restored),to_jsonb(new_request),blocked);
END
$recover$;
