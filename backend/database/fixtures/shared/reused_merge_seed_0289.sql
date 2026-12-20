-- Actual writers create two successive personal generations using one shared
-- target. The stale sample additionally updates that target's project head
-- during the second generation. No synthetic business-history mutations.
CREATE TEMP TABLE scope_0289 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject
FROM (SELECT label,'0289-'||label||'-'||gen_random_uuid() AS subject
  FROM (VALUES ('due'),('control'),('stale')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0289.example.test',v.subject) c;
CREATE TEMP TABLE merges_0289(label text,epoch integer,generation_id uuid,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,split_request_id uuid,ended_at timestamptz,known_fingerprint text,pending_fingerprint text,
  resolution_fingerprint text,assignments jsonb,choices jsonb,PRIMARY KEY(label,epoch));
CREATE TEMP TABLE contacts_0289(label text,kind text,contact_id text);
CREATE TEMP TABLE observations_0289(label text,first_generation uuid,original_facts jsonb,after_reactivation jsonb,
  after_second_end jsonb,proof_on_reactivation boolean,proof_after_contact boolean,proof_after_end boolean,
  original_receipts jsonb);
INSERT INTO app_data.user_current_projects(app_user_id,project_id)
SELECT app_user_id,project_id FROM scope_0289 ON CONFLICT(app_user_id) DO UPDATE SET project_id=excluded.project_id;

DO $seed$
DECLARE c record; shared_id uuid; second_id uuid; third_id uuid; preview uuid; generation uuid; later_generation uuid;
  activation1 uuid:=gen_random_uuid(); activation2 uuid:=gen_random_uuid(); split1 uuid:=gen_random_uuid(); split2 uuid:=gen_random_uuid();
  contact text; code text; pending uuid; links jsonb; inventory jsonb; plan jsonb;
  assignments jsonb; choices jsonb; ended timestamptz; initial_facts jsonb; receipts jsonb; on_activation jsonb;
  activation_proof boolean; contact_proof boolean; terminal_proof boolean; current_rev integer;
BEGIN
  FOR c IN SELECT * FROM scope_0289 ORDER BY label LOOP
    PERFORM app_data.select_personal_project_context('https://synthetic-0289.example.test',c.subject,c.project_id);
    SELECT (target->>'target_id')::uuid INTO STRICT shared_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0289 shared','+1 312 555 0289',NULL,'0289-shared');
    SELECT (target->>'target_id')::uuid INTO STRICT second_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0289 first partner','+1 312 555 0289',NULL,'0289-first-partner');
    SELECT (target->>'target_id')::uuid INTO STRICT third_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0289 second partner','+1 312 555 0289',NULL,'0289-second-partner');
    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
      'https://synthetic-0289.example.test',c.subject,c.project_id,shared_id,second_id);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      activation1,preview,shared_id,shared_id,second_id,shared_id);

    contact:='0289-'||c.app_user_id||'-first-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',shared_id,'targetType','person','responseLevel',1,
      'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0289-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0289 first known',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0289 first contact rejected: %',code; END IF;
    INSERT INTO contacts_0289 VALUES(c.label,'first-known',contact);
    PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,shared_id,
      1,1,'active','0289 first relationship','progress_update',NULL,'0289-first-project',NULL);

    contact:='0289-'||c.app_user_id||'-unknown';
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0289-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0289 first unknown',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
    IF code<>'accepted' THEN RAISE EXCEPTION '0289 unknown contact rejected: %',code; END IF;
    INSERT INTO contacts_0289 VALUES(c.label,'unknown',contact);
    pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
      gen_random_uuid(),generation,contact,1,2,'yes',false,true);
    assignments:=jsonb_build_array(jsonb_build_object('pending_fact_id',pending,'source_target_id',second_id));
    inventory:=app_private.read_personal_merge_unassigned_contact_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation);
    plan:=app_private.plan_unassigned_personal_merge_contact_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,generation,
      inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',assignments);
    SELECT jsonb_agg(jsonb_build_object('contact_id',slot->>'contact_id','source_target_id',slot->>'source_target_id',
      'candidate_kind','pending','pending_fact_id',pending) ORDER BY slot->>'contact_id',(slot->>'source_target_id')::uuid)
    INTO choices FROM jsonb_array_elements(plan->'source_slots') slot;
    ended:=app_private.confirm_personal_merge_contact_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,split1,generation,
      inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',plan->>'resolution_fingerprint',assignments,choices);
    INSERT INTO merges_0289 VALUES(c.label,1,generation,shared_id,second_id,preview,activation1,split1,ended,
      inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',plan->>'resolution_fingerprint',assignments,choices);
    initial_facts:=pg_temp.catalog_0289(generation);
    receipts:=pg_temp.immutable_first_0289(generation);
    IF jsonb_array_length(initial_facts)<2 OR app_private.personal_merge_contact_resolution_proof_v1(c.app_user_id,split1) IS NOT TRUE
    THEN RAISE EXCEPTION '0289 first native direct confirmation proof missing'; END IF;

    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
      'https://synthetic-0289.example.test',c.subject,c.project_id,shared_id,third_id);
    later_generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      activation2,preview,shared_id,shared_id,third_id,shared_id);
    on_activation:=pg_temp.catalog_0289(generation);
    activation_proof:=app_private.personal_merge_contact_resolution_proof_v1(c.app_user_id,split1);
    IF NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1
        WHERE promotion_target_id=shared_id AND generation_id=later_generation)
      OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE generation_id=generation)
    THEN RAISE EXCEPTION '0289 target did not actually change active generation'; END IF;

    contact:='0289-'||c.app_user_id||'-second-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',shared_id,'targetType','person','responseLevel',3,
      'followUpConsent','yes','institutionRepresentativeConfirmed',false,'confirmStageZero',false));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0289-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0289 second known',
      'occurredAtUtc','2024-01-02T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0289 second-generation contact rejected: %',code; END IF;
    INSERT INTO contacts_0289 VALUES(c.label,'second-known',contact);
    contact_proof:=app_private.personal_merge_contact_resolution_proof_v1(c.app_user_id,split1);
    IF c.label='stale' THEN
      SELECT current_revision INTO STRICT current_rev FROM app_data.promotion_target_project_relationships
      WHERE promotion_target_id=shared_id AND project_id=c.project_id;
      PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,shared_id,
        current_rev,2,'active','0289 second relationship','progress_update',NULL,'0289-second-project',NULL);
    END IF;
    plan:=app_private.read_known_source_personal_merge_split_plan_v1(c.app_user_id,c.workspace_id,c.project_id,later_generation);
    IF (plan->>'fact_count')::bigint<1 THEN RAISE EXCEPTION '0289 second split has no actual facts: %',plan; END IF;
    ended:=app_private.end_known_source_personal_target_merge_generation_v1(c.app_user_id,c.workspace_id,c.project_id,
      split2,later_generation,plan->>'fact_fingerprint');
    INSERT INTO merges_0289 VALUES(c.label,2,later_generation,shared_id,third_id,preview,activation2,split2,ended,
      plan->>'fact_fingerprint',NULL,NULL,NULL,NULL);
    terminal_proof:=app_private.personal_merge_contact_resolution_proof_v1(c.app_user_id,split1);
    INSERT INTO observations_0289 VALUES(c.label,generation,initial_facts,on_activation,pg_temp.catalog_0289(generation),
      activation_proof,contact_proof,terminal_proof,receipts);
    IF receipts IS DISTINCT FROM pg_temp.immutable_first_0289(generation)
    THEN RAISE EXCEPTION '0289 later writer altered earlier immutable facts'; END IF;
  END LOOP;
END
$seed$;
