-- Caller owns the transaction. Two independent, fully confirmed personal merges.
\set ON_ERROR_STOP on
\if :{?mixed_reuse_0290}
-- The caller supplies the same root shape, including a third independent account.
\elif :{?combined_personal_0285}
CREATE TEMP TABLE scope_0283 AS
SELECT *, 'https://synthetic-0280.example.test'::text AS issuer FROM scope_0280 WHERE label IN ('due','control');
\else
CREATE TEMP TABLE scope_0283 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject,
  'https://synthetic-0283.example.test'::text AS issuer
FROM (SELECT label,'0283-'||label||'-'||gen_random_uuid()::text AS subject
  FROM (VALUES ('due'),('control')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0283.example.test',v.subject) c;
\endif
INSERT INTO app_data.user_current_projects(app_user_id,project_id)
SELECT app_user_id,project_id FROM scope_0283
ON CONFLICT(app_user_id) DO UPDATE SET project_id=excluded.project_id;

CREATE TEMP TABLE merge_0283(label text,generation_id uuid,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,mixed_request_id uuid,confirmed_at timestamptz,
  known_fingerprint text,contact_fingerprint text,project_fingerprint text,resolution_fingerprint text,
  contact_assignments jsonb,contact_choices jsonb,project_assignments jsonb,project_choices jsonb,
  explicit_entry_ack jsonb,mixed_plan jsonb);
CREATE TEMP TABLE pending_0283(label text,kind text,pending_fact_id uuid,request_id uuid,source_target_id uuid);
CREATE TEMP TABLE contacts_0283(label text,kind text,contact_id text);
CREATE TEMP TABLE children_0283(label text,kind text,document jsonb);

DO $seed$
DECLARE c record; first_id uuid; second_id uuid; preview uuid; activation uuid:=gen_random_uuid(); generation uuid;
  mixed_request uuid:=gen_random_uuid(); contact text; code text; pending uuid; stage_request uuid; links jsonb;
  cp jsonb; pp jsonb; plan jsonb; cc jsonb; pc jsonb; ca jsonb; pa jsonb; ack jsonb; ended timestamptz;
BEGIN
  FOR c IN SELECT * FROM scope_0283 ORDER BY label LOOP
    PERFORM app_data.select_personal_project_context(c.issuer,c.subject,c.project_id);
    SELECT (target->>'target_id')::uuid INTO STRICT first_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0283 first','+1 312 555 0283',NULL,'0283-first');
    SELECT (target->>'target_id')::uuid INTO STRICT second_id FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0283 second','+1 312 555 0283',NULL,'0283-second');
    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
      c.issuer,c.subject,c.project_id,first_id,second_id);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      activation,preview,first_id,first_id,second_id,first_id);

    contact:='0283-'||c.app_user_id||'-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',first_id,'targetType','person','responseLevel',1,
      'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0283-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0283 known',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
      'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,
      'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0283 known contact rejected: %',code; END IF;
    INSERT INTO contacts_0283 VALUES(c.label,'known',contact);
    PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,first_id,
      1,1,'active','0283 known project','progress_update',NULL,'0283-known-project',NULL);

    contact:='0283-'||c.app_user_id||'-unknown';
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0283-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0283 unknown',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
      'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,
      'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
    IF code<>'accepted' THEN RAISE EXCEPTION '0283 unknown contact rejected: %',code; END IF;
    INSERT INTO contacts_0283 VALUES(c.label,'unknown',contact);
    stage_request:=gen_random_uuid();
    pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
      stage_request,generation,contact,1,2,'yes',false,true);
    INSERT INTO pending_0283 VALUES(c.label,'contact',pending,stage_request,second_id);
    stage_request:=gen_random_uuid();
    SELECT pending_fact_id INTO STRICT pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
      c.app_user_id,c.workspace_id,c.project_id,stage_request,generation,2,'paused','0283 unknown project',
      'progress_update',NULL);
    INSERT INTO pending_0283 VALUES(c.label,'project',pending,stage_request,second_id);

    SELECT app_private.read_personal_merge_unassigned_contact_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation)
      INTO cp;
    SELECT app_private.read_personal_merge_unassigned_project_relationship_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation)
      INTO pp;
    SELECT jsonb_agg(jsonb_build_object('pending_fact_id',pending_fact_id,'source_target_id',source_target_id))
      FILTER (WHERE kind='contact'),
      jsonb_agg(jsonb_build_object('pending_fact_id',pending_fact_id,'source_target_id',source_target_id))
      FILTER (WHERE kind='project')
      INTO ca,pa FROM pending_0283 WHERE label=c.label;
    plan:=app_private.plan_personal_merge_mixed_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,generation,
      cp->'known_source_plan'->>'fact_fingerprint',cp->>'pending_fingerprint',pp->>'pending_fingerprint',ca,pa);
    SELECT jsonb_agg(jsonb_build_object('contact_id',slot->>'contact_id','source_target_id',slot->>'source_target_id',
      'candidate_kind',CASE WHEN slot->>'contact_id'=contact AND (slot->>'source_target_id')::uuid=second_id THEN 'pending' ELSE 'current' END,
      'pending_fact_id',CASE WHEN slot->>'contact_id'=contact AND (slot->>'source_target_id')::uuid=second_id THEN
        (SELECT pending_fact_id::text FROM pending_0283 WHERE label=c.label AND kind='contact') ELSE NULL END)
      ORDER BY slot->>'contact_id',(slot->>'source_target_id')::uuid)
      INTO cc FROM jsonb_array_elements(plan->'contact_resolution_plan'->'source_slots') slot;
    SELECT jsonb_agg(jsonb_build_object('project_id',slot->>'project_id','source_target_id',slot->>'source_target_id',
      'candidate_kind',CASE WHEN (slot->>'source_target_id')::uuid=second_id THEN 'pending' ELSE 'current' END,
      'pending_fact_id',CASE WHEN (slot->>'source_target_id')::uuid=second_id THEN
        (SELECT pending_fact_id::text FROM pending_0283 WHERE label=c.label AND kind='project') ELSE NULL END)
      ORDER BY (slot->>'project_id')::uuid,(slot->>'source_target_id')::uuid)
      INTO pc FROM jsonb_array_elements(plan->'project_relationship_resolution_plan'->'source_slots') slot;
    SELECT coalesce(jsonb_agg(jsonb_build_object('project_id',choice->>'project_id','source_target_id',choice->>'source_target_id',
      'pending_fact_id',choice->>'pending_fact_id')),'[]'::jsonb) INTO ack
    FROM jsonb_array_elements(pc) choice JOIN jsonb_array_elements(plan->'project_relationship_resolution_plan'->'source_slots') slot
      ON choice->>'project_id'=slot->>'project_id' AND choice->>'source_target_id'=slot->>'source_target_id'
    WHERE slot->'current_relationship'='null'::jsonb;
    IF jsonb_array_length(ack)<>1 THEN RAISE EXCEPTION '0283 expected one explicit entry: %',plan; END IF;
    ended:=app_private.confirm_personal_merge_mixed_resolutions_v2(c.app_user_id,c.workspace_id,c.project_id,
      mixed_request,generation,cp->'known_source_plan'->>'fact_fingerprint',cp->>'pending_fingerprint',
      pp->>'pending_fingerprint',plan->>'resolution_fingerprint',ca,cc,pa,pc,ack);
    INSERT INTO merge_0283 VALUES(c.label,generation,first_id,second_id,preview,activation,mixed_request,ended,
      cp->'known_source_plan'->>'fact_fingerprint',cp->>'pending_fingerprint',pp->>'pending_fingerprint',
      plan->>'resolution_fingerprint',ca,cc,pa,pc,ack,plan);
  END LOOP;
END
$seed$;

-- Child proofs are the actual immutable confirmation records, captured after
-- the real writer has completed. They can be compared after independent work.
INSERT INTO children_0283
SELECT m.label,'mixed',to_jsonb(r) FROM merge_0283 m
JOIN scope_0283 s USING(label)
JOIN app_private.personal_merge_mixed_resolution_requests_v1 r
  ON r.actor_app_user_id=s.app_user_id AND r.request_id=m.mixed_request_id
UNION ALL SELECT m.label,'entry',to_jsonb(r) FROM merge_0283 m
JOIN scope_0283 s USING(label)
JOIN app_private.personal_merge_mixed_project_entry_requests_v1 r
  ON r.actor_app_user_id=s.app_user_id AND r.request_id=m.mixed_request_id
UNION ALL SELECT m.label,'origin',to_jsonb(r) FROM merge_0283 m
JOIN scope_0283 s USING(label)
JOIN app_private.personal_merge_mixed_project_entry_origins_v1 r
  ON r.actor_app_user_id=s.app_user_id AND r.request_id=m.mixed_request_id;
-- Capture each actual native child row as well as the mixed/entry receipts.
DO $native_children$
DECLARE relation regclass;
BEGIN
  FOREACH relation IN ARRAY ARRAY[
    'app_private.personal_merge_contact_resolution_requests_v1'::regclass,
    'app_private.personal_merge_contact_history_applications_v1'::regclass,
    'app_private.personal_merge_contact_current_revisions_v1'::regclass,
    'app_private.personal_merge_contact_current_choices_v1'::regclass,
    'app_private.personal_merge_project_relationship_resolution_requests_v1'::regclass,
    'app_private.personal_merge_project_relationship_history_applications_v1'::regclass,
    'app_private.personal_merge_project_relationship_current_choices_v1'::regclass,
    'app_private.personal_target_merge_end_events_v1'::regclass
  ] LOOP
    EXECUTE format('INSERT INTO children_0283
      SELECT m.label,%L,to_jsonb(r) FROM %s r JOIN merge_0283 m ON r.request_id=m.mixed_request_id
      JOIN scope_0283 s ON s.label=m.label AND s.app_user_id=r.actor_app_user_id',relation::text,relation);
  END LOOP;
END
$native_children$;

DO $verify$
DECLARE m record; s record; replay timestamptz; sample_count integer:=CASE WHEN EXISTS (SELECT FROM scope_0283 WHERE label='stale') THEN 3 ELSE 2 END;
BEGIN
  IF (SELECT count(*) FROM merge_0283)<>sample_count OR (SELECT count(*) FROM pending_0283)<>sample_count*2
    OR (SELECT count(*) FROM children_0283 WHERE kind='mixed')<>sample_count
    OR (SELECT count(*) FROM children_0283 WHERE kind='entry')<>sample_count
    OR (SELECT count(*) FROM children_0283 WHERE kind='origin')<>sample_count
  THEN RAISE EXCEPTION '0283 missing confirmation children'; END IF;
  FOR m IN SELECT * FROM merge_0283 LOOP
    SELECT * INTO STRICT s FROM scope_0283 WHERE label=m.label;
    IF app_private.personal_merge_mixed_project_entry_resolution_proof_v1(s.app_user_id,m.mixed_request_id)
      IS DISTINCT FROM true THEN RAISE EXCEPTION '0283 native child proof failed'; END IF;
    replay:=app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,
      m.mixed_request_id,m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,
      m.resolution_fingerprint,m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack);
    IF replay IS DISTINCT FROM m.confirmed_at THEN RAISE EXCEPTION '0283 mixed replay differs'; END IF;
  END LOOP;
END
$verify$;
