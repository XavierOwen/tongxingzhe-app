-- Three disjoint personal merge contracts, with real CSV-created targets in
-- the direct-contact contract. The third account keeps an open generation.
CREATE TEMP TABLE scope_0295 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,subject,
  'https://synthetic-0295.example.test'::text AS issuer
FROM (SELECT label,'0295-'||label||'-'||gen_random_uuid()::text AS subject
  FROM (VALUES ('due'),('control'),('open')) v(label)) v
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0295.example.test',v.subject) c;
CREATE TEMP TABLE scope_0283 AS SELECT * FROM scope_0295 WHERE label IN ('due','control');
\set mixed_reuse_0290 1
\ir confirmed_split_seed_0283.sql
\unset mixed_reuse_0290

CREATE TEMP TABLE csv_0295(label text PRIMARY KEY,preview_id uuid,request_id uuid,created_targets jsonb,requested_rows jsonb,actions jsonb);
CREATE TEMP TABLE direct_0295(label text PRIMARY KEY,generation_id uuid,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,split_request_id uuid,ended_at timestamptz,known_fingerprint text,pending_fingerprint text,
  resolution_fingerprint text,assignments jsonb,choices jsonb,pending_fact_id uuid);
CREATE TEMP TABLE terminal_0295(label text PRIMARY KEY,generation_id uuid,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,dispatch_request_id uuid,dispatch_result jsonb);
CREATE TEMP TABLE terminal_pending_0295(label text,kind text,pending_fact_id uuid,generation_id uuid,request_id uuid);
CREATE TEMP TABLE contacts_0295(label text,kind text,contact_id text);
CREATE TEMP TABLE end_manifest_0295(generation_id uuid PRIMARY KEY,fact_count bigint,fact_fingerprint text,ended_at timestamptz);

CREATE FUNCTION pg_temp.capture_end_0295() RETURNS trigger LANGUAGE plpgsql AS $capture$
DECLARE manifest record;
BEGIN
  IF EXISTS (SELECT FROM terminal_0295 WHERE generation_id=NEW.generation_id) THEN
    SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(NEW.generation_id);
    IF (manifest.fact_count,manifest.fact_fingerprint) IS DISTINCT FROM (NEW.fact_count,NEW.fact_fingerprint)
    THEN RAISE EXCEPTION '0295 actual pre-anonymization manifest differs from retention receipt'; END IF;
    INSERT INTO end_manifest_0295 VALUES(NEW.generation_id,manifest.fact_count,manifest.fact_fingerprint,NEW.ended_at_utc);
  END IF;
  RETURN NEW;
END
$capture$;
CREATE TRIGGER capture_end_0295 BEFORE INSERT ON app_private.personal_target_merge_end_events_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.capture_end_0295();

DO $seed$
DECLARE c record; preview record; imported record; first_id uuid; second_id uuid; pair_preview uuid; generation uuid;
  csv_request uuid:=gen_random_uuid(); direct_activation uuid:=gen_random_uuid(); direct_request uuid:=gen_random_uuid();
  terminal_activation uuid:=gen_random_uuid(); dispatch uuid:=gen_random_uuid();
  rows_json jsonb:='[
    {"target_type":"person","display_name":"0295 Imported First","phone":"+1 312 555 0295","email":"pair-0295@example.test"},
    {"target_type":"person","display_name":"0295 Imported Second","phone":"+1 312 555 0295","email":"pair-0295@example.test"}
  ]'::jsonb;
  actions jsonb:='["create_separate","create_separate"]'::jsonb;
  contact text; code text; pending uuid; stage_request uuid; links jsonb; plan jsonb; inventory jsonb;
  assignments jsonb; choices jsonb; ended timestamptz; result jsonb; family text;
BEGIN
  FOR c IN SELECT * FROM scope_0295 ORDER BY label LOOP
    PERFORM app_data.select_personal_project_context(c.issuer,c.subject,c.project_id);
    FOREACH family IN ARRAY CASE WHEN c.label='open' THEN ARRAY['terminal'] ELSE ARRAY['direct','terminal'] END LOOP
      IF family='direct' THEN
        SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(c.issuer,c.subject,c.project_id,rows_json);
        IF preview.hinted_rows IS DISTINCT FROM ARRAY[1,2] THEN RAISE EXCEPTION '0295 expected duplicate import hints'; END IF;
        SELECT * INTO STRICT imported FROM app_data.confirm_personal_target_csv_import_v1(c.issuer,c.subject,c.project_id,
          preview.preview_id,csv_request,rows_json,actions);
        IF imported.outcome<>'confirmed' OR imported.created_count<>2 OR jsonb_array_length(imported.created_targets)<>2
        THEN RAISE EXCEPTION '0295 actual CSV import failed'; END IF;
        INSERT INTO csv_0295 VALUES(c.label,preview.preview_id,csv_request,imported.created_targets,rows_json,actions);
        first_id:=(imported.created_targets->0->>'target_id')::uuid;
        second_id:=(imported.created_targets->1->>'target_id')::uuid;
      ELSE
        SELECT (target->>'target_id')::uuid INTO STRICT first_id FROM app_data.create_promotion_target(
          c.app_user_id,c.workspace_id,c.project_id,'person','0295 retention first','+1 312 555 0296',NULL,'0295-terminal-first');
        SELECT (target->>'target_id')::uuid INTO STRICT second_id FROM app_data.create_promotion_target(
          c.app_user_id,c.workspace_id,c.project_id,'person','0295 retention second','+1 312 555 0296',NULL,'0295-terminal-second');
      END IF;

      SELECT preview_id INTO STRICT pair_preview FROM app_data.preview_personal_target_pair_v1(c.issuer,c.subject,c.project_id,first_id,second_id);
      generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
        CASE WHEN family='direct' THEN direct_activation ELSE terminal_activation END,pair_preview,first_id,first_id,second_id,first_id);
      contact:='0295-'||c.app_user_id||'-'||family||'-known';
      links:=jsonb_build_array(jsonb_build_object('targetId',first_id,'targetType','person','responseLevel',1,
        'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
      SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
        'contact.submit.v1','0295-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
        'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0295 '||family||' known',
        'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
        'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
      IF code<>'accepted' THEN RAISE EXCEPTION '0295 % known contact rejected: %',family,code; END IF;
      INSERT INTO contacts_0295 VALUES(c.label,family||'-known',contact);
      PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,first_id,
        1,1,'active','0295 known project','progress_update',NULL,'0295-'||family||'-known-project',NULL);

      contact:='0295-'||c.app_user_id||'-'||family||'-unknown';
      SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
        'contact.submit.v1','0295-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
        'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0295 '||family||' unknown',
        'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
        'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
      IF code<>'accepted' THEN RAISE EXCEPTION '0295 % unknown contact rejected: %',family,code; END IF;
      INSERT INTO contacts_0295 VALUES(c.label,family||'-unknown',contact);
      stage_request:=gen_random_uuid();
      pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
        stage_request,generation,contact,1,2,'yes',false,true);

      IF family='direct' THEN
        assignments:=jsonb_build_array(jsonb_build_object('pending_fact_id',pending,'source_target_id',second_id));
        inventory:=app_private.read_personal_merge_unassigned_contact_plan_v1(c.app_user_id,c.workspace_id,c.project_id,generation);
        plan:=app_private.plan_unassigned_personal_merge_contact_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,generation,
          inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',assignments);
        SELECT jsonb_agg(jsonb_build_object('contact_id',slot->>'contact_id','source_target_id',slot->>'source_target_id',
          'candidate_kind','pending','pending_fact_id',pending) ORDER BY slot->>'contact_id',(slot->>'source_target_id')::uuid)
        INTO choices FROM jsonb_array_elements(plan->'source_slots') slot;
        ended:=app_private.confirm_personal_merge_contact_resolutions_v1(c.app_user_id,c.workspace_id,c.project_id,direct_request,generation,
          inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',plan->>'resolution_fingerprint',assignments,choices);
        INSERT INTO direct_0295 VALUES(c.label,generation,first_id,second_id,pair_preview,direct_activation,direct_request,ended,
          inventory->'known_source_plan'->>'fact_fingerprint',inventory->>'pending_fingerprint',plan->>'resolution_fingerprint',assignments,choices,pending);
      ELSE
        INSERT INTO terminal_pending_0295 VALUES(c.label,'contact',pending,generation,stage_request);
        stage_request:=gen_random_uuid();
        SELECT pending_fact_id INTO STRICT pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
          c.app_user_id,c.workspace_id,c.project_id,stage_request,generation,2,'paused','0295 terminal unknown project','progress_update',NULL);
        INSERT INTO terminal_pending_0295 VALUES(c.label,'project',pending,generation,stage_request);
        INSERT INTO terminal_0295 VALUES(c.label,generation,first_id,second_id,pair_preview,terminal_activation,NULL,NULL);
        IF c.label<>'open' THEN
          UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
          WHERE promotion_target_id IN (first_id,second_id);
          SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
          FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,dispatch) d;
          IF jsonb_array_length(result) IS DISTINCT FROM 1 OR result->0->>'unit_kind'<>'generation'
            OR (result->0->>'unit_id')::uuid<>generation OR result->0->>'outcome'<>'expired'
            OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,dispatch) IS NOT TRUE
          THEN RAISE EXCEPTION '0295 actual retention dispatch failed: %',result; END IF;
          UPDATE terminal_0295 SET dispatch_request_id=dispatch,dispatch_result=result WHERE label=c.label;
        END IF;
      END IF;
    END LOOP;
  END LOOP;
END
$seed$;
DROP TRIGGER capture_end_0295 ON app_private.personal_target_merge_end_events_v1;
DROP FUNCTION pg_temp.capture_end_0295();
