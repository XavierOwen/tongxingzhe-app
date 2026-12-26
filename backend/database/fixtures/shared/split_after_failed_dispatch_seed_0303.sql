CREATE TEMP TABLE split_after_failure_0303(
  generation_id uuid,first_target uuid,second_target uuid,skipped_target uuid,contact_id text,
  split_request_id uuid,dispatch_request_id uuid,confirmed_at timestamptz,ending_row jsonb,confirmation_row jsonb,
  known_fingerprint text,contact_fingerprint text,project_fingerprint text,resolution_fingerprint text,
  contact_assignments jsonb,contact_choices jsonb,project_assignments jsonb,project_choices jsonb);

DO $split$
DECLARE a record; m record; original record; skipped uuid; contact text; code text; pending_contact uuid; pending_project uuid;
  pending_contact_name text; links jsonb; contact_plan jsonb; project_plan jsonb; plan jsonb; ca jsonb; pa jsonb; cc jsonb; pc jsonb;
  split_request uuid:=gen_random_uuid(); later uuid:=gen_random_uuid(); ended timestamptz; result jsonb;
  ending_row jsonb; confirmation_row jsonb; saved jsonb; versions jsonb; months integer;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT m FROM merges_0280 WHERE label='due' AND kind='institution';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
  SELECT promotion_target_id INTO STRICT skipped FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,outcome)=(a.app_user_id,original.request_id,'skipped');
  IF NOT EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1
    WHERE (actor_app_user_id,request_id,generation_id,outcome)=(a.app_user_id,original.request_id,m.generation_id,'failed'))
  THEN RAISE EXCEPTION '0303 original actual failed generation missing'; END IF;

  -- The expired generation cannot immediately use the original split plan.
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  BEGIN
    PERFORM app_private.read_known_source_personal_merge_split_plan_v1(a.app_user_id,a.workspace_id,a.project_id,m.generation_id);
    RAISE EXCEPTION '0303 directly split an originally due generation';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM<>'known-source personal merge split plan is forbidden' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0303 refusal of originally due split wrote rows'; END IF;

  -- Record a real synthetic contact from two months ago for both still
  -- active members. The native twelve-month review now uses this fact.
  contact:='0303-'||a.app_user_id||'-recent';
  SELECT jsonb_agg(jsonb_build_object('targetId',target_id,'targetType','institution','responseLevel',NULL::int,
    'followUpConsent','not_applicable','institutionRepresentativeConfirmed',true,'confirmStageZero',true) ORDER BY target_id)
  INTO links FROM unnest(ARRAY[m.first_target,m.second_target]) ids(target_id);
  SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(a.app_user_id,contact||'-submit',1,
    'contact.submit.v1','0303-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',a.workspace_id,
    'projectId',a.project_id,'questionnaireVersionId',a.questionnaire_version_id,'reason','0303 actual recent source contact',
    'occurredAtUtc',clock_timestamp()-interval '2 months','occurredTimeZone','UTC','channel','video_call',
    'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
  IF code<>'accepted' OR (SELECT count(*) FROM app_data.contact_target_links l WHERE l.contact_id=contact
      AND l.merge_generation_id=m.generation_id AND l.promotion_target_id IN (m.first_target,m.second_target))<>2
    OR (app_data.promotion_target_review_due_at(m.first_target)>clock_timestamp()) IS NOT TRUE
    OR (app_data.promotion_target_review_due_at(m.second_target)>clock_timestamp()) IS NOT TRUE
  THEN RAISE EXCEPTION '0303 actual contact did not restore both original members to their review window: %',code; END IF;

  SELECT p.pending_fact_id,r.contact_id INTO STRICT pending_contact,pending_contact_name
  FROM pending_0280 p JOIN app_private.personal_merge_unassigned_contact_requests_v1 r USING(pending_fact_id)
  WHERE p.generation_id=m.generation_id AND p.source_type='contact';
  SELECT pending_fact_id INTO STRICT pending_project FROM pending_0280
  WHERE generation_id=m.generation_id AND source_type='project';
  ca:=jsonb_build_array(jsonb_build_object('pending_fact_id',pending_contact,'source_target_id',m.second_target));
  pa:=jsonb_build_array(jsonb_build_object('pending_fact_id',pending_project,'source_target_id',m.second_target));
  contact_plan:=app_private.read_personal_merge_unassigned_contact_plan_v1(a.app_user_id,a.workspace_id,a.project_id,m.generation_id);
  project_plan:=app_private.read_personal_merge_unassigned_project_relationship_plan_v1(a.app_user_id,a.workspace_id,a.project_id,m.generation_id);
  plan:=app_private.plan_personal_merge_mixed_resolutions_v1(a.app_user_id,a.workspace_id,a.project_id,m.generation_id,
    contact_plan->'known_source_plan'->>'fact_fingerprint',contact_plan->>'pending_fingerprint',project_plan->>'pending_fingerprint',ca,pa);
  SELECT jsonb_agg(jsonb_build_object('contact_id',slot->>'contact_id','source_target_id',slot->>'source_target_id',
    'candidate_kind',CASE WHEN slot->>'contact_id'=pending_contact_name AND (slot->>'source_target_id')::uuid=m.second_target THEN 'pending' ELSE 'current' END,
    'pending_fact_id',CASE WHEN slot->>'contact_id'=pending_contact_name AND (slot->>'source_target_id')::uuid=m.second_target THEN pending_contact END)
    ORDER BY slot->>'contact_id',(slot->>'source_target_id')::uuid)
  INTO cc FROM jsonb_array_elements(plan->'contact_resolution_plan'->'source_slots') slot;
  SELECT jsonb_agg(jsonb_build_object('project_id',slot->>'project_id','source_target_id',slot->>'source_target_id',
    'candidate_kind',CASE WHEN (slot->>'source_target_id')::uuid=m.second_target THEN 'pending' ELSE 'current' END,
    'pending_fact_id',CASE WHEN (slot->>'source_target_id')::uuid=m.second_target THEN pending_project END)
    ORDER BY (slot->>'project_id')::uuid,(slot->>'source_target_id')::uuid)
  INTO pc FROM jsonb_array_elements(plan->'project_relationship_resolution_plan'->'source_slots') slot;
  ended:=app_private.confirm_personal_merge_mixed_resolutions_v1(a.app_user_id,a.workspace_id,a.project_id,split_request,m.generation_id,
    contact_plan->'known_source_plan'->>'fact_fingerprint',contact_plan->>'pending_fingerprint',project_plan->>'pending_fingerprint',
    plan->>'resolution_fingerprint',ca,cc,pa,pc);
  SELECT to_jsonb(e) INTO STRICT ending_row FROM app_private.personal_target_merge_end_events_v1 e WHERE e.generation_id=m.generation_id;
  SELECT to_jsonb(r) INTO STRICT confirmation_row FROM app_private.personal_merge_mixed_resolution_requests_v1 r
  WHERE (r.actor_app_user_id,r.request_id,r.generation_id)=(a.app_user_id,split_request,m.generation_id);
  IF (ending_row->>'request_id')::uuid<>split_request OR ending_row->>'operation'<>'personal_target_known_source_merge_end'
    OR ending_row->>'reason'<>'known_source_split' OR (ending_row->>'ended_at_utc')::timestamptz<>ended
    OR (ending_row->>'fact_count')::bigint<=0
    OR app_private.personal_merge_mixed_resolution_proof_v1(a.app_user_id,split_request) IS NOT TRUE
    OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE generation_id=m.generation_id)
  THEN RAISE EXCEPTION '0303 real mixed confirmation did not end the exact original generation'; END IF;

  -- The legitimate fixture policy writer makes the two-month-old contact
  -- due under a one-month policy. The unrelated earlier skipped ordinary
  -- target is aged only to close its own control obligation.
  months:=app_data.configure_promotion_target_retention_policy(a.app_user_id,a.workspace_id,a.project_id,1);
  IF months IS DISTINCT FROM 1
    OR (app_data.promotion_target_review_due_at(m.first_target)<=clock_timestamp()) IS NOT TRUE
    OR (app_data.promotion_target_review_due_at(m.second_target)<=clock_timestamp()) IS NOT TRUE
  THEN RAISE EXCEPTION '0303 actual policy writer did not make the original pair members individually due'; END IF;
  UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
  WHERE promotion_target_id=skipped AND workspace_id=a.workspace_id AND status='active';
  IF NOT FOUND THEN RAISE EXCEPTION '0303 original ordinary skip not available to independent retry'; END IF;
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,later) d;
  IF jsonb_array_length(result) IS DISTINCT FROM 3 OR EXISTS (SELECT FROM jsonb_array_elements(result) r
      WHERE r->>'unit_kind'<>'target' OR r->>'outcome'<>'expired'
        OR (r->>'unit_id')::uuid NOT IN (m.first_target,m.second_target,skipped))
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,later) IS NOT TRUE
  THEN RAISE EXCEPTION '0303 real dispatcher did not expire the three ordinary roots: %',result; END IF;
  INSERT INTO dispatch_evidence_0300
  SELECT a.label,'later-ordinary',later,result,x.parent_row,x.units FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,later) x;
  INSERT INTO split_after_failure_0303
  VALUES(m.generation_id,m.first_target,m.second_target,skipped,contact,split_request,later,ended,ending_row,confirmation_row,
    contact_plan->'known_source_plan'->>'fact_fingerprint',contact_plan->>'pending_fingerprint',project_plan->>'pending_fingerprint',
    plan->>'resolution_fingerprint',ca,cc,pa,pc);
  INSERT INTO contacts_0280 VALUES('due',contact,'refresh-before-mixed');
END
$split$;
