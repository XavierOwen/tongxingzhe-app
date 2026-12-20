-- Caller owns the transaction. Two actors each exercise three distinct direct split contracts.
\set ON_ERROR_STOP on
\if :{?combined_personal_0285}
CREATE TEMP TABLE scope_0286 AS
SELECT *, 'https://synthetic-0280.example.test'::text AS issuer FROM scope_0280 WHERE label IN ('due','control');
\else
CREATE TEMP TABLE scope_0286 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject,
  'https://synthetic-0286.example.test'::text AS issuer
FROM (SELECT label,'0286-'||label||'-'||gen_random_uuid()::text AS subject
  FROM (VALUES ('due'),('control')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0286.example.test',v.subject) c;
\endif
INSERT INTO app_data.user_current_projects(app_user_id,project_id)
SELECT app_user_id,project_id FROM scope_0286
ON CONFLICT(app_user_id) DO UPDATE SET project_id=excluded.project_id;

CREATE TEMP TABLE merge_0286(label text,kind text,generation_id uuid,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,split_request_id uuid,ended_at timestamptz,
  known_fingerprint text,pending_fingerprint text,resolution_fingerprint text,assignments jsonb,choices jsonb);
CREATE TEMP TABLE pending_0286(label text,kind text,pending_fact_id uuid,request_id uuid,source_target_id uuid);
CREATE TEMP TABLE contacts_0286(label text,kind text,contact_id text);
CREATE TEMP TABLE requests_0286(kind text PRIMARY KEY,activation_id uuid,split_id uuid);
INSERT INTO requests_0286 SELECT kind,gen_random_uuid(),gen_random_uuid() FROM (VALUES ('known'),('contact'),('project')) t(kind);

DO $seed$
DECLARE c record; first_id uuid; second_id uuid; preview uuid; generation uuid; contract record; contact text; code text; pending uuid; stage_request uuid; links jsonb;
  inventory jsonb; plan jsonb; assignments jsonb; choices jsonb; ended timestamptz;
BEGIN
  FOR c IN SELECT * FROM scope_0286 ORDER BY label LOOP
  FOR contract IN TABLE requests_0286 LOOP
    inventory:=NULL; plan:=NULL; assignments:=NULL; choices:=NULL;
    PERFORM app_data.select_personal_project_context(c.issuer,c.subject,c.project_id);
    SELECT (target->>'target_id')::uuid INTO STRICT first_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0286 first','+1 312 555 0286',NULL,'0286-'||contract.kind||'-first');
    SELECT (target->>'target_id')::uuid INTO STRICT second_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0286 second','+1 312 555 0286',NULL,'0286-'||contract.kind||'-second');
    IF contract.kind='project' THEN
      contact:='0286-'||c.app_user_id||'-project-entry';
      SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
        'contact.submit.v1','0286-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
        'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0286 preactivation second project entry',
        'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
        'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,
        'targetLinks',jsonb_build_array(jsonb_build_object('targetId',second_id,'targetType','person','responseLevel',1,
          'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true))));
      IF code<>'accepted' THEN RAISE EXCEPTION '0286 preactivation entry rejected: %',code; END IF;
      INSERT INTO contacts_0286 VALUES(c.label,'project-entry',contact);
    END IF;
    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
      c.issuer,c.subject,c.project_id,first_id,second_id);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      contract.activation_id,preview,first_id,first_id,second_id,first_id);

    contact:='0286-'||c.app_user_id||'-'||contract.kind||'-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',first_id,'targetType','person','responseLevel',1,
      'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0286-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0286 known',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
      'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,
      'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0286 known contact rejected: %',code; END IF;
    INSERT INTO contacts_0286 VALUES(c.label,contract.kind||'-known',contact);
    PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,first_id,
      1,1,'active','0286 known project','progress_update',NULL,'0286-'||contract.kind||'-known-project',NULL);

    IF contract.kind='known' THEN
      plan:=app_private.read_known_source_personal_merge_split_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation);
      IF (plan->>'fact_count')::bigint<2 THEN RAISE EXCEPTION '0286 known manifest is empty or missing real facts: %',plan; END IF;
      ended:=app_private.end_known_source_personal_target_merge_generation_v1(c.app_user_id,c.workspace_id,c.project_id,
        contract.split_id,generation,plan->>'fact_fingerprint');
      inventory:=jsonb_build_object('known_source_plan',plan);
    ELSIF contract.kind='contact' THEN
      contact:='0286-'||c.app_user_id||'-contact-unknown';
      SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
        'contact.submit.v1','0286-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
        'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0286 explicit unknown contact',
        'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
        'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
      IF code<>'accepted' THEN RAISE EXCEPTION '0286 unknown contact rejected: %',code; END IF;
      INSERT INTO contacts_0286 VALUES(c.label,'contact-unknown',contact);
      stage_request:=gen_random_uuid();
      pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
        stage_request,generation,contact,1,2,'yes',false,true);
      INSERT INTO pending_0286 VALUES(c.label,'contact',pending,stage_request,second_id);
      assignments:=jsonb_build_array(jsonb_build_object('pending_fact_id',pending,'source_target_id',second_id));
      inventory:=app_private.read_personal_merge_unassigned_contact_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation);
      plan:=app_private.plan_unassigned_personal_merge_contact_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,generation,
        inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',assignments);
      SELECT jsonb_agg(jsonb_build_object('contact_id',slot->>'contact_id','source_target_id',slot->>'source_target_id',
        'candidate_kind','pending','pending_fact_id',pending) ORDER BY slot->>'contact_id',(slot->>'source_target_id')::uuid)
        INTO choices FROM jsonb_array_elements(plan->'source_slots') slot;
      ended:=app_private.confirm_personal_merge_contact_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,
        contract.split_id,generation,inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',
        plan->>'resolution_fingerprint',assignments,choices);
    ELSE
      stage_request:=gen_random_uuid();
      SELECT pending_fact_id INTO STRICT pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
        c.app_user_id,c.workspace_id,c.project_id,stage_request,generation,2,'paused','0286 unknown project','progress_update',NULL);
      INSERT INTO pending_0286 VALUES(c.label,'project',pending,stage_request,second_id);
      assignments:=jsonb_build_array(jsonb_build_object('pending_fact_id',pending,'source_target_id',second_id));
      inventory:=app_private.read_personal_merge_unassigned_project_relationship_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation);
      plan:=app_private.plan_personal_merge_project_relationship_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,generation,
        inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',assignments);
      SELECT jsonb_agg(jsonb_build_object('project_id',slot->>'project_id','source_target_id',slot->>'source_target_id',
        'candidate_kind','pending','pending_fact_id',pending) ORDER BY (slot->>'project_id')::uuid,(slot->>'source_target_id')::uuid)
        INTO choices FROM jsonb_array_elements(plan->'source_slots') slot;
      ended:=app_private.confirm_personal_merge_project_relationship_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,
        contract.split_id,generation,inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',
        plan->>'resolution_fingerprint',assignments,choices);
    END IF;
    INSERT INTO merge_0286 VALUES(c.label,contract.kind,generation,first_id,second_id,preview,contract.activation_id,contract.split_id,
      ended,inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',plan->>'resolution_fingerprint',assignments,choices);
  END LOOP;
  END LOOP;
END
$seed$;
