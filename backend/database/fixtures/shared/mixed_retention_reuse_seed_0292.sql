-- Two independent accounts run the native mixed-v2 confirmation before reuse.
CREATE TEMP TABLE scope_0283 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject,
  'https://synthetic-0292.example.test'::text AS issuer
FROM (SELECT label,'0292-'||label||'-'||gen_random_uuid()::text AS subject
  FROM (VALUES ('due'),('control')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0292.example.test',v.subject) c;
\set mixed_reuse_0290 1
\ir confirmed_split_seed_0283.sql
\unset mixed_reuse_0290

CREATE TEMP TABLE terminal_0292(label text PRIMARY KEY,generation_id uuid,shared_target uuid,third_target uuid,preview_id uuid,
  activation_request_id uuid,dispatch_request_id uuid,known_contact_id text,unknown_contact_id text,
  original_history jsonb,original_catalog jsonb,head_before jsonb,catalog_before_dispatch jsonb,
  proof_after_activation boolean,proof_before_dispatch boolean,results jsonb);
CREATE TEMP TABLE terminal_pending_0292(label text,kind text,pending_fact_id uuid,generation_id uuid,request_id uuid);
CREATE TEMP TABLE end_manifest_0292(generation_id uuid PRIMARY KEY,fact_count bigint,fact_fingerprint text,ended_at timestamptz);

CREATE FUNCTION pg_temp.capture_end_0292() RETURNS trigger LANGUAGE plpgsql AS $capture$
DECLARE manifest record;
BEGIN
  IF EXISTS (SELECT FROM terminal_0292 WHERE generation_id=NEW.generation_id) THEN
    SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(NEW.generation_id);
    IF (manifest.fact_count,manifest.fact_fingerprint) IS DISTINCT FROM (NEW.fact_count,NEW.fact_fingerprint)
    THEN RAISE EXCEPTION '0292 actual pre-anonymization manifest differs from ending receipt'; END IF;
    INSERT INTO end_manifest_0292 VALUES(NEW.generation_id,manifest.fact_count,manifest.fact_fingerprint,NEW.ended_at_utc);
  END IF;
  RETURN NEW;
END
$capture$;
CREATE TRIGGER capture_end_0292 BEFORE INSERT ON app_private.personal_target_merge_end_events_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.capture_end_0292();

DO $seed$
DECLARE c record; m record; third uuid; preview uuid; generation uuid; activation uuid:=gen_random_uuid();
  dispatch uuid:=gen_random_uuid(); stage_request uuid; pending uuid; known_contact text; unknown_contact text;
  code text; links jsonb; history jsonb; catalog jsonb; head jsonb; activated_proof boolean; prior_proof boolean; result jsonb;
BEGIN
  FOR c IN SELECT * FROM scope_0283 ORDER BY label LOOP
    SELECT * INTO STRICT m FROM merge_0283 WHERE label=c.label;
    history:=pg_temp.immutable_mixed_0290(m.generation_id);
    catalog:=pg_temp.catalog_0290(m.generation_id);
    SELECT to_jsonb(p) INTO STRICT head FROM app_data.promotion_target_project_relationships p
    WHERE p.promotion_target_id=m.second_target AND p.project_id=c.project_id;
    IF app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id) IS NOT TRUE
      OR jsonb_array_length(catalog)<>10
    THEN RAISE EXCEPTION '0292 original actual mixed proof missing'; END IF;

    SELECT (target->>'target_id')::uuid INTO STRICT third FROM app_data.create_promotion_target(
      c.app_user_id,c.workspace_id,c.project_id,'person','0292 later partner','+1 312 555 0283',NULL,'0292-later-partner');
    SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
      c.issuer,c.subject,c.project_id,m.second_target,third);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      activation,preview,m.second_target,m.second_target,third,m.second_target);
    activated_proof:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    IF activated_proof IS NOT TRUE OR pg_temp.catalog_0290(m.generation_id) IS DISTINCT FROM catalog
      OR NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1
        WHERE generation_id=generation AND promotion_target_id=m.second_target)
    THEN RAISE EXCEPTION '0292 reactivation failed or changed original mixed proof'; END IF;

    known_contact:='0292-'||c.app_user_id||'-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',m.second_target,'targetType','person','responseLevel',3,
      'followUpConsent','yes','institutionRepresentativeConfirmed',false,'confirmStageZero',false),
      jsonb_build_object('targetId',third,'targetType','person','responseLevel',2,
        'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,known_contact||'-submit',1,
      'contact.submit.v1','0292-device',known_contact,0,jsonb_build_object('contactId',known_contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0292 next known',
      'occurredAtUtc','2024-01-02T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0292 second-generation contact rejected: %',code; END IF;
    PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,third,
      1,1,'active','0292 new partner project','progress_update',NULL,'0292-known-project',NULL);

    unknown_contact:='0292-'||c.app_user_id||'-unknown';
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,unknown_contact||'-submit',1,
      'contact.submit.v1','0292-device',unknown_contact,0,jsonb_build_object('contactId',unknown_contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0292 next unknown',
      'occurredAtUtc','2024-01-02T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
    IF code<>'accepted' THEN RAISE EXCEPTION '0292 second-generation unknown contact rejected: %',code; END IF;
    stage_request:=gen_random_uuid();
    pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
      stage_request,generation,unknown_contact,1,2,'yes',false,true);
    INSERT INTO terminal_pending_0292 VALUES(c.label,'contact',pending,generation,stage_request);
    stage_request:=gen_random_uuid();
    SELECT pending_fact_id INTO STRICT pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
      c.app_user_id,c.workspace_id,c.project_id,stage_request,generation,2,'paused','0292 pending project','progress_update',NULL);
    INSERT INTO terminal_pending_0292 VALUES(c.label,'project',pending,generation,stage_request);

    -- Age only these synthetic newly merged objects to exercise the real due selector.
    UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
    WHERE promotion_target_id IN (m.second_target,third);
    prior_proof:=app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id);
    IF prior_proof IS NOT TRUE OR history IS DISTINCT FROM pg_temp.immutable_mixed_0290(m.generation_id)
      OR catalog IS DISTINCT FROM pg_temp.catalog_0290(m.generation_id)
      OR app_data.promotion_target_review_due_at(m.second_target)>clock_timestamp()
      OR app_data.promotion_target_review_due_at(third)>clock_timestamp()
      OR app_data.promotion_target_review_due_at(m.first_target)<=clock_timestamp()
    THEN RAISE EXCEPTION '0292 old mixed proof changed before actual retention'; END IF;
    INSERT INTO terminal_0292 VALUES(c.label,generation,m.second_target,third,preview,activation,dispatch,known_contact,unknown_contact,
      history,catalog,head,pg_temp.catalog_0290(m.generation_id),activated_proof,prior_proof,NULL);

    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,dispatch) d;
    IF jsonb_array_length(result) IS DISTINCT FROM 1 OR result->0->>'unit_kind'<>'generation'
      OR (result->0->>'unit_id')::uuid<>generation OR result->0->>'outcome'<>'expired'
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,dispatch) IS DISTINCT FROM true
    THEN RAISE EXCEPTION '0292 actual dispatch failed for %: %',c.label,result; END IF;
    UPDATE terminal_0292 SET results=result WHERE label=c.label;
  END LOOP;
END
$seed$;
DROP TRIGGER capture_end_0292 ON app_private.personal_target_merge_end_events_v1;
DROP FUNCTION pg_temp.capture_end_0292();
