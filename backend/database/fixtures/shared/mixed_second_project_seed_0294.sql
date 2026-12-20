-- Use the native mixed-v2 seed, then send its explicit-entry target through
-- another explicit entry in a separately created personal project.
CREATE TEMP TABLE scope_0283 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject,
  'https://synthetic-0294.example.test'::text AS issuer
FROM (SELECT label,'0294-'||label||'-'||gen_random_uuid()::text AS subject
  FROM (VALUES ('due'),('control'),('stale')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0294.example.test',v.subject) c;
\set mixed_reuse_0290 1
\ir confirmed_split_seed_0283.sql
\unset mixed_reuse_0290

CREATE TEMP TABLE later_0294(label text PRIMARY KEY,project_id uuid,questionnaire_version_id uuid,
  generation_id uuid,shared_target uuid,new_target uuid,preview_id uuid,activation_request_id uuid,mixed_request_id uuid,confirmed_at timestamptz,
  known_fingerprint text,contact_fingerprint text,project_fingerprint text,resolution_fingerprint text,
  contact_assignments jsonb,contact_choices jsonb,project_assignments jsonb,project_choices jsonb,explicit_entry_ack jsonb,
  known_contact_id text,unknown_contact_id text,contact_pending_id uuid,project_pending_id uuid);
CREATE TEMP TABLE observations_0294(label text PRIMARY KEY,old_catalog jsonb,old_history jsonb,old_proof_on_reactivation boolean,
  old_proof_after_second boolean,second_catalog jsonb,second_history jsonb,second_head jsonb,
  old_proof_after_edit boolean,second_proof_after_edit boolean);

DO $seed$
DECLARE c record; m record; p record; new_target uuid; preview uuid; generation uuid;
  activation uuid:=gen_random_uuid(); mixed_request uuid:=gen_random_uuid(); known_contact text; unknown_contact text; code text; links jsonb;
  contact_pending uuid; project_pending uuid; cp jsonb; pp jsonb; ca jsonb; pa jsonb; plan jsonb; cc jsonb; pc jsonb;
  ack jsonb; ended timestamptz; old_catalog jsonb; old_history jsonb; second_catalog jsonb; second_history jsonb; second_head jsonb;
  on_activation boolean; old_after_second boolean; old_after_edit boolean; second_after_edit boolean; current_rev integer;
BEGIN
  FOR c IN SELECT * FROM scope_0283 ORDER BY label LOOP
    SELECT * INTO STRICT m FROM merge_0283 WHERE label=c.label;
    old_catalog:=pg_temp.catalog_0290(m.generation_id);
    old_history:=pg_temp.immutable_mixed_0290(m.generation_id);
    SELECT * INTO STRICT p FROM app_data.create_personal_project_context(c.issuer,c.subject,'0294 second project');
    IF p.app_user_id<>c.app_user_id OR p.workspace_id<>c.workspace_id OR p.project_id=c.project_id
      OR EXISTS (SELECT FROM app_data.promotion_target_project_relationships
        WHERE promotion_target_id=m.second_target AND project_id=p.project_id)
    THEN RAISE EXCEPTION '0294 project B is not a distinct, unentered project'; END IF;

    SELECT (target->>'target_id')::uuid INTO STRICT new_target FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,p.project_id,'person','0294 next partner','+1 312 555 0283',NULL,'0294-next-partner');
    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(c.issuer,c.subject,p.project_id,m.second_target,new_target);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,p.project_id,
      activation,preview,m.second_target,m.second_target,new_target,m.second_target);
    on_activation:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    IF on_activation IS NOT TRUE OR pg_temp.catalog_0290(m.generation_id) IS DISTINCT FROM old_catalog
      OR NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1
        WHERE generation_id=generation AND promotion_target_id=m.second_target)
    THEN RAISE EXCEPTION '0294 reactivation did not retain old proof'; END IF;

    known_contact:='0294-'||c.app_user_id||'-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',new_target,'targetType','person','responseLevel',1,
      'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,known_contact||'-submit',1,
      'contact.submit.v1','0294-device',known_contact,0,jsonb_build_object('contactId',known_contact,'workspaceId',c.workspace_id,
      'projectId',p.project_id,'questionnaireVersionId',p.questionnaire_version_id,'reason','0294 known',
      'occurredAtUtc','2024-01-02T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
      'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0294 second-project known contact rejected: %',code; END IF;
    PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,p.project_id,new_target,
      1,1,'active','0294 known project','progress_update',NULL,'0294-known-project',NULL);

    unknown_contact:='0294-'||c.app_user_id||'-unknown';
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,unknown_contact||'-submit',1,
      'contact.submit.v1','0294-device',unknown_contact,0,jsonb_build_object('contactId',unknown_contact,'workspaceId',c.workspace_id,
      'projectId',p.project_id,'questionnaireVersionId',p.questionnaire_version_id,'reason','0294 unknown',
      'occurredAtUtc','2024-01-02T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
      'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
    IF code<>'accepted' THEN RAISE EXCEPTION '0294 second-project unknown contact rejected: %',code; END IF;
    contact_pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,p.project_id,
      gen_random_uuid(),generation,unknown_contact,1,2,'yes',false,true);
    SELECT pending_fact_id INTO STRICT project_pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
      c.app_user_id,c.workspace_id,p.project_id,gen_random_uuid(),generation,2,'paused','0294 unknown project','progress_update',NULL);

    cp:=app_private.read_personal_merge_unassigned_contact_plan_v1(c.app_user_id,c.workspace_id,p.project_id,generation);
    pp:=app_private.read_personal_merge_unassigned_project_relationship_plan_v1(c.app_user_id,c.workspace_id,p.project_id,generation);
    ca:=jsonb_build_array(jsonb_build_object('pending_fact_id',contact_pending,'source_target_id',m.second_target));
    pa:=jsonb_build_array(jsonb_build_object('pending_fact_id',project_pending,'source_target_id',m.second_target));
    plan:=app_private.plan_personal_merge_mixed_resolutions_v1(c.app_user_id,c.workspace_id,p.project_id,generation,
      cp->'known_source_plan'->>'fact_fingerprint',cp->>'pending_fingerprint',pp->>'pending_fingerprint',ca,pa);
    SELECT jsonb_agg(jsonb_build_object('contact_id',slot->>'contact_id','source_target_id',slot->>'source_target_id',
      'candidate_kind',CASE WHEN slot->>'contact_id'=unknown_contact AND (slot->>'source_target_id')::uuid=m.second_target THEN 'pending' ELSE 'current' END,
      'pending_fact_id',CASE WHEN slot->>'contact_id'=unknown_contact AND (slot->>'source_target_id')::uuid=m.second_target THEN contact_pending ELSE NULL END)
      ORDER BY slot->>'contact_id',(slot->>'source_target_id')::uuid) INTO cc
    FROM jsonb_array_elements(plan->'contact_resolution_plan'->'source_slots') slot;
    SELECT jsonb_agg(jsonb_build_object('project_id',slot->>'project_id','source_target_id',slot->>'source_target_id',
      'candidate_kind',CASE WHEN (slot->>'source_target_id')::uuid=m.second_target THEN 'pending' ELSE 'current' END,
      'pending_fact_id',CASE WHEN (slot->>'source_target_id')::uuid=m.second_target THEN project_pending ELSE NULL END)
      ORDER BY (slot->>'project_id')::uuid,(slot->>'source_target_id')::uuid) INTO pc
    FROM jsonb_array_elements(plan->'project_relationship_resolution_plan'->'source_slots') slot;
    SELECT coalesce(jsonb_agg(jsonb_build_object('project_id',choice->>'project_id','source_target_id',choice->>'source_target_id',
      'pending_fact_id',choice->>'pending_fact_id')),'[]'::jsonb) INTO ack
    FROM jsonb_array_elements(pc) choice JOIN jsonb_array_elements(plan->'project_relationship_resolution_plan'->'source_slots') slot
      ON choice->>'project_id'=slot->>'project_id' AND choice->>'source_target_id'=slot->>'source_target_id'
    WHERE slot->'current_relationship'='null'::jsonb;
    IF ack IS DISTINCT FROM jsonb_build_array(jsonb_build_object('project_id',p.project_id,'source_target_id',m.second_target,'pending_fact_id',project_pending))
    THEN RAISE EXCEPTION '0294 second project did not request exactly one entry for reused target: %',ack; END IF;
    ended:=app_private.confirm_personal_merge_mixed_resolutions_v2(c.app_user_id,c.workspace_id,p.project_id,mixed_request,generation,
      cp->'known_source_plan'->>'fact_fingerprint',cp->>'pending_fingerprint',pp->>'pending_fingerprint',
      plan->>'resolution_fingerprint',ca,cc,pa,pc,ack);
    INSERT INTO later_0294 VALUES(c.label,p.project_id,p.questionnaire_version_id,generation,m.second_target,new_target,
      preview,activation,mixed_request,ended,cp->'known_source_plan'->>'fact_fingerprint',cp->>'pending_fingerprint',
      pp->>'pending_fingerprint',plan->>'resolution_fingerprint',ca,cc,pa,pc,ack,known_contact,unknown_contact,contact_pending,project_pending);
    old_after_second:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    second_catalog:=pg_temp.catalog_0290(generation);
    second_history:=pg_temp.immutable_mixed_0290(generation);
    SELECT to_jsonb(r) INTO STRICT second_head FROM app_data.promotion_target_project_relationships r
    WHERE r.promotion_target_id=m.second_target AND r.project_id=p.project_id;
    IF old_after_second IS NOT TRUE
      OR app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,mixed_request) IS NOT TRUE
      OR pg_temp.catalog_0290(m.generation_id) IS DISTINCT FROM old_catalog
      OR pg_temp.immutable_mixed_0290(m.generation_id) IS DISTINCT FROM old_history
      OR jsonb_array_length(second_catalog)<>10
    THEN RAISE EXCEPTION '0294 second mixed confirmation did not preserve both original proofs'; END IF;

    IF c.label='stale' THEN
      current_rev:=(second_head->>'current_revision')::integer;
      PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,p.project_id,m.second_target,
        current_rev,3,'active','0294 after second confirmation','progress_update',NULL,'0294-after-second-project',NULL);
    END IF;
    old_after_edit:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    second_after_edit:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,mixed_request);
    INSERT INTO observations_0294 VALUES(c.label,old_catalog,old_history,on_activation,old_after_second,second_catalog,second_history,second_head,
      old_after_edit,second_after_edit);
  END LOOP;
END
$seed$;
