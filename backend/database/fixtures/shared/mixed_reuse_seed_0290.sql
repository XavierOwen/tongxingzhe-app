-- Three independent accounts first complete the exact native mixed-v2 contract.
CREATE TEMP TABLE scope_0283 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject,
  'https://synthetic-0290.example.test'::text AS issuer
FROM (SELECT label,'0290-'||label||'-'||gen_random_uuid()::text AS subject
  FROM (VALUES ('due'),('control'),('stale')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0290.example.test',v.subject) c;
\ir confirmed_split_seed_0283.sql

CREATE TEMP TABLE later_0290(label text PRIMARY KEY,generation_id uuid,shared_target uuid,first_generation uuid,
  third_target uuid,preview_id uuid,activation_request_id uuid,split_request_id uuid,ended_at timestamptz,
  known_fingerprint text,contact_id text);
CREATE TEMP TABLE observations_0290(label text PRIMARY KEY,original_facts jsonb,after_reactivation jsonb,after_contact jsonb,
  after_second_end jsonb,proof_on_reactivation boolean,proof_after_contact boolean,proof_after_end boolean,
  original_history jsonb);

DO $seed$
DECLARE c record; m record; third_id uuid; preview uuid; generation uuid; activation uuid:=gen_random_uuid();
  split uuid:=gen_random_uuid(); contact text; code text; links jsonb; plan jsonb; ended timestamptz;
  original jsonb; on_activation jsonb; after_contact jsonb; history jsonb;
  activation_proof boolean; contact_proof boolean; terminal_proof boolean; current_rev integer;
BEGIN
  FOR c IN SELECT * FROM scope_0283 ORDER BY label LOOP
    SELECT * INTO STRICT m FROM merge_0283 WHERE label=c.label;
    original:=pg_temp.catalog_0290(m.generation_id);
    history:=pg_temp.immutable_mixed_0290(m.generation_id);
    IF jsonb_array_length(original)<2 OR app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id) IS NOT TRUE
    THEN RAISE EXCEPTION '0290 first native mixed proof missing'; END IF;

    SELECT (target->>'target_id')::uuid INTO STRICT third_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0290 next partner','+1 312 555 0283',NULL,'0290-next-partner');
    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
      c.issuer,c.subject,c.project_id,m.second_target,third_id);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      activation,preview,m.second_target,m.second_target,third_id,m.second_target);
    on_activation:=pg_temp.catalog_0290(m.generation_id);
    activation_proof:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    IF NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1
      WHERE generation_id=generation AND promotion_target_id=m.second_target)
      OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE generation_id=m.generation_id)
    THEN RAISE EXCEPTION '0290 explicit-entry target not reused'; END IF;

    contact:='0290-'||c.app_user_id||'-next-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',m.second_target,'targetType','person','responseLevel',3,
      'followUpConsent','yes','institutionRepresentativeConfirmed',false,'confirmStageZero',false));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0290-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0290 next known',
      'occurredAtUtc','2024-01-02T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0290 next contact rejected: %',code; END IF;
    after_contact:=pg_temp.catalog_0290(m.generation_id);
    contact_proof:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    IF c.label='stale' THEN
      SELECT current_revision INTO STRICT current_rev FROM app_data.promotion_target_project_relationships
      WHERE promotion_target_id=m.second_target AND project_id=c.project_id;
      PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,m.second_target,
        current_rev,3,'active','0290 later project relationship','progress_update',NULL,'0290-later-project',NULL);
    END IF;
    plan:=app_private.read_known_source_personal_merge_split_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation);
    IF (plan->>'fact_count')::bigint<1 THEN RAISE EXCEPTION '0290 empty second split'; END IF;
    ended:=app_private.end_known_source_personal_target_merge_generation_v1(c.app_user_id,c.workspace_id,c.project_id,
      split,generation,plan->>'fact_fingerprint');
    terminal_proof:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    INSERT INTO later_0290 VALUES(c.label,generation,m.second_target,m.generation_id,third_id,preview,activation,split,ended,
      plan->>'fact_fingerprint',contact);
    INSERT INTO observations_0290 VALUES(c.label,original,on_activation,after_contact,pg_temp.catalog_0290(m.generation_id),
      activation_proof,contact_proof,terminal_proof,history);
    IF history IS DISTINCT FROM pg_temp.immutable_mixed_0290(m.generation_id)
    THEN RAISE EXCEPTION '0290 later writer modified earlier immutable facts'; END IF;
  END LOOP;
END
$seed$;
