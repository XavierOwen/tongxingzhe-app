CREATE FUNCTION pg_temp.dispatch_snapshot_0300(actor uuid,request uuid)
RETURNS TABLE(parent_row jsonb,units jsonb) LANGUAGE sql AS $snapshot$
SELECT jsonb_build_array(to_jsonb(r),r.ctid,r.xmin::text),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(u),u.ctid,u.xmin::text) ORDER BY u.unit_ordinal)
    FROM app_private.personal_target_expiry_dispatch_units_v1 u WHERE (u.actor_app_user_id,u.request_id)=($1,$2))
FROM app_private.personal_target_expiry_dispatch_requests_v1 r WHERE (r.actor_app_user_id,r.request_id)=($1,$2)
$snapshot$;

CREATE FUNCTION pg_temp.retry_partial_dispatch_0300() RETURNS void LANGUAGE plpgsql AS $retry$
DECLARE c record; original record; saved record; failed uuid; skipped uuid; original_manifest record; ended record;
  transition record; request uuid; result jsonb; item record; before_replays jsonb; before_versions jsonb;
BEGIN
  SELECT * INTO STRICT c FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
  SELECT generation_id INTO STRICT failed FROM merges_0280 WHERE label='due' AND kind='institution';
  SELECT t.target_id INTO STRICT skipped FROM targets_0280 t WHERE t.label='due'
    AND NOT EXISTS (SELECT FROM merges_0280 m WHERE m.label=t.label AND t.target_id IN (m.first_target,m.second_target));
  SELECT * INTO STRICT saved FROM pg_temp.dispatch_snapshot_0300(c.app_user_id,original.request_id);
  IF (saved.parent_row,saved.units) IS DISTINCT FROM (original.parent_row,original.units)
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,original.request_id) IS NOT TRUE
    OR (SELECT count(*) FROM app_private.personal_target_merge_active_members_v1 WHERE generation_id=failed)<>2
    OR (app_data.promotion_target_review_due_at(skipped)>clock_timestamp()) IS NOT TRUE
  THEN RAISE EXCEPTION '0300 original rejected batch not present before retry'; END IF;

  SELECT * INTO STRICT original_manifest FROM app_private.personal_target_merge_known_source_manifest_v1(failed);
  FOR transition IN SELECT * FROM (VALUES ('generation-retry','generation',failed),('target-retry','target',skipped)) t(phase,kind,unit_id) LOOP
    IF transition.kind='target' THEN
      -- Advance only the formerly skipped fixture target's synthetic
      -- retention clock, then let a new legitimate request process it.
      UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
      WHERE promotion_target_id=skipped AND status='active' AND workspace_id=c.workspace_id;
      IF NOT FOUND THEN RAISE EXCEPTION '0300 missing formerly skipped ordinary target'; END IF;
    END IF;
    request:=gen_random_uuid();
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,request) d;
    IF jsonb_array_length(result) IS DISTINCT FROM 1
      OR NOT result @> jsonb_build_array(jsonb_build_object('unit_kind',transition.kind,'unit_id',transition.unit_id,'outcome','expired'))
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,request) IS NOT TRUE
    THEN RAISE EXCEPTION '0300 new request did not complete its original unresolved unit: %',result; END IF;
    INSERT INTO dispatch_evidence_0300
    SELECT c.label,transition.phase,request,result,x.parent_row,x.units FROM pg_temp.dispatch_snapshot_0300(c.app_user_id,request) x;
  END LOOP;

  SELECT * INTO STRICT ended FROM app_private.personal_target_merge_end_events_v1 WHERE generation_id=failed;
  IF (ended.fact_count,ended.fact_fingerprint) IS DISTINCT FROM (original_manifest.fact_count,original_manifest.fact_fingerprint)
    OR ended.fact_count<=0 OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE workspace_id=c.workspace_id)
    OR (SELECT count(*) FROM app_data.promotion_targets t JOIN targets_0280 x ON x.target_id=t.promotion_target_id
      WHERE x.label='due' AND t.status='anonymized')<>5
    OR EXISTS (SELECT FROM pending_0280 p JOIN app_data.personal_merge_unassigned_contact_facts_v1 f USING(pending_fact_id) WHERE p.generation_id=failed)
    OR EXISTS (SELECT FROM pending_0280 p JOIN app_data.personal_merge_unassigned_project_relationship_facts_v1 f USING(pending_fact_id) WHERE p.generation_id=failed)
    OR (SELECT count(*) FROM pending_0280 p JOIN app_private.personal_merge_unassigned_contact_purges_v1 q USING(pending_fact_id)
      WHERE (p.generation_id,q.generation_id,q.purged_at_utc)=(failed,failed,ended.ended_at_utc))<>1
    OR (SELECT count(*) FROM pending_0280 p JOIN app_private.personal_merge_unassigned_project_relationship_purges_v1 q USING(pending_fact_id)
      WHERE (p.generation_id,q.generation_id,q.purged_at_utc)=(failed,failed,ended.ended_at_utc))<>1
  THEN RAISE EXCEPTION '0300 retry did not preserve exact ending or complete every unresolved unit'; END IF;
  INSERT INTO end_manifest_0280 VALUES(failed,ended.fact_count,ended.fact_fingerprint,ended.ended_at_utc);

  before_replays:=pg_temp.fixture_database_state();
  before_versions:=pg_temp.row_versions_0290();
  FOR item IN SELECT * FROM dispatch_evidence_0300 WHERE label='due' ORDER BY phase LOOP
    SELECT * INTO STRICT saved FROM pg_temp.dispatch_snapshot_0300(c.app_user_id,item.request_id);
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,item.request_id) d;
    IF (saved.parent_row,saved.units) IS DISTINCT FROM (item.parent_row,item.units)
      OR result IS DISTINCT FROM item.result
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,item.request_id) IS NOT TRUE
    THEN RAISE EXCEPTION '0300 native replay changed original results or row versions in %',item.phase; END IF;
  END LOOP;
  IF before_replays IS DISTINCT FROM pg_temp.fixture_database_state() OR before_versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0300 exact original and retry replays wrote data'; END IF;
END
$retry$;
