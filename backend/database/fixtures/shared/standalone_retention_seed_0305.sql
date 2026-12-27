CREATE TEMP TABLE standalone_0305(generation_id uuid,first_target uuid,second_target uuid,ordinary_target uuid,
  generation_request_id uuid,ordinary_mutation_id text,ended_at timestamptz,ordinary_result jsonb,
  generation_receipt jsonb,ordinary_receipt jsonb);

DO $complete$
DECLARE a record; m record; original record; failed record; skipped record; manifest record; ending record; ordinary_event record;
  direct_request uuid:=gen_random_uuid(); mutation text:='0305-ordinary-'||gen_random_uuid()::text;
  ended timestamptz; result jsonb; saved jsonb; versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT m FROM merges_0280 WHERE label='due' AND kind='institution';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
  SELECT * INTO STRICT failed FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,generation_id,outcome)=(a.app_user_id,original.request_id,m.generation_id,'failed');
  SELECT * INTO STRICT skipped FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,outcome,failure_code)=(a.app_user_id,original.request_id,'skipped','not_due');

  SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(m.generation_id);
  ended:=app_private.expire_known_source_personal_target_merge_generation_v1(
    a.app_user_id,a.workspace_id,a.project_id,direct_request,m.generation_id);
  SELECT e.*,jsonb_build_array(to_jsonb(e),e.ctid,e.xmin::text) AS snapshot INTO STRICT ending
  FROM app_private.personal_target_merge_end_events_v1 e WHERE e.generation_id=m.generation_id;
  IF (ending.actor_app_user_id,ending.workspace_id,ending.project_id,ending.request_id,ending.ended_at_utc)
      IS DISTINCT FROM (a.app_user_id,a.workspace_id,a.project_id,direct_request,ended)
    OR ending.request_id=failed.child_request_id OR ending.operation<>'personal_target_known_source_merge_expire'
    OR ending.reason<>'retention_expired' OR ending.outcome<>'ended' OR ending.target_count<>2
    OR (ending.fact_count,ending.fact_fingerprint) IS DISTINCT FROM (manifest.fact_count,manifest.fact_fingerprint)
    OR ending.fact_count<=0
    OR (SELECT count(*) FROM pending_0280 p JOIN app_private.personal_merge_unassigned_contact_purges_v1 q USING(pending_fact_id)
      WHERE (p.generation_id,q.generation_id,q.purged_at_utc)=(m.generation_id,m.generation_id,ended))<>1
    OR (SELECT count(*) FROM pending_0280 p JOIN app_private.personal_merge_unassigned_project_relationship_purges_v1 q USING(pending_fact_id)
      WHERE (p.generation_id,q.generation_id,q.purged_at_utc)=(m.generation_id,m.generation_id,ended))<>1
  THEN RAISE EXCEPTION '0305 actual independent generation ending lost original scope, manifest or pending purge'; END IF;
  INSERT INTO end_manifest_0280 VALUES(m.generation_id,ending.fact_count,ending.fact_fingerprint,ended);

  -- The earlier ordinary skip is still not due on its own. After the
  -- expected real refusal, advance only its synthetic retention clock.
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  BEGIN
    PERFORM app_data.apply_promotion_target_retention_action(a.app_user_id,a.workspace_id,a.project_id,
      skipped.promotion_target_id,'anonymize','retention_expired',mutation);
    RAISE EXCEPTION '0305 skipped ordinary target expired before due';
  EXCEPTION WHEN SQLSTATE '22023' THEN
    IF SQLERRM<>'promotion target retention is not expired' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0305 real due refusal changed data'; END IF;
  UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
  WHERE promotion_target_id=skipped.promotion_target_id AND workspace_id=a.workspace_id AND status='active';
  IF NOT FOUND THEN RAISE EXCEPTION '0305 missing original skipped ordinary target'; END IF;
  SELECT r.result INTO STRICT result FROM app_data.apply_promotion_target_retention_action(a.app_user_id,a.workspace_id,a.project_id,
    skipped.promotion_target_id,'anonymize','retention_expired',mutation) r;
  SELECT e.*,jsonb_build_array(to_jsonb(e),e.ctid,e.xmin::text) AS snapshot INTO STRICT ordinary_event
  FROM app_data.promotion_target_retention_events e
  WHERE (e.actor_app_user_id,e.workspace_id,e.promotion_target_id,e.mutation_id)
    =(a.app_user_id,a.workspace_id,skipped.promotion_target_id,mutation);
  IF result IS DISTINCT FROM jsonb_build_object('target_id',skipped.promotion_target_id,'status','anonymized',
      'duplicate',false,'review_due_at',NULL::text)
    OR ordinary_event.event_type<>'anonymized' OR ordinary_event.reason<>'retention_expired' OR ordinary_event.occurred_at<=ended
    OR ordinary_event.mutation_id='owner-expiry-v1:'||skipped.child_request_id::text
  THEN RAISE EXCEPTION '0305 actual independent ordinary ending did not retain its exact receipt'; END IF;
  INSERT INTO standalone_0305 VALUES(m.generation_id,m.first_target,m.second_target,skipped.promotion_target_id,
    direct_request,mutation,ended,result,ending.snapshot,ordinary_event.snapshot);
END
$complete$;
