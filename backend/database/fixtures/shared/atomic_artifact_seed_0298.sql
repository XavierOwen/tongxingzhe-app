-- The same two real organization actors also import and expire a personal
-- pair. All writers run before account expiry, with their actual identities.
CREATE TEMP TABLE scope_0298 AS
SELECT CASE WHEN p.actor_id=a.app_user_id THEN 'due' ELSE 'control' END AS label,
  p.actor_id AS app_user_id,p.workspace_id,p.project_id,p.questionnaire_version_id,a.cycle,i.issuer,i.subject
FROM personal_0288 p CROSS JOIN actor_0226 a JOIN app_data.external_identities i ON i.app_user_id=p.actor_id;
CREATE TEMP TABLE imports_0298(label text PRIMARY KEY,preview_id uuid,request_id uuid,created_targets jsonb,requested_rows jsonb,actions jsonb);
CREATE TEMP TABLE terminal_0298(label text PRIMARY KEY,generation_id uuid,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,dispatch_request_id uuid,dispatch_result jsonb,known_contact_id text,unknown_contact_id text);
CREATE TEMP TABLE pending_0298(label text,kind text,pending_fact_id uuid,generation_id uuid,request_id uuid);
CREATE TEMP TABLE end_manifest_0298(generation_id uuid PRIMARY KEY,fact_count bigint,fact_fingerprint text,ended_at timestamptz);

CREATE FUNCTION pg_temp.capture_end_0298() RETURNS trigger LANGUAGE plpgsql AS $capture$
DECLARE manifest record;
BEGIN
  IF EXISTS (SELECT FROM terminal_0298 WHERE generation_id=NEW.generation_id) THEN
    SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(NEW.generation_id);
    IF (manifest.fact_count,manifest.fact_fingerprint) IS DISTINCT FROM (NEW.fact_count,NEW.fact_fingerprint)
    THEN RAISE EXCEPTION '0298 actual pre-anonymization manifest differs'; END IF;
    INSERT INTO end_manifest_0298 VALUES(NEW.generation_id,manifest.fact_count,manifest.fact_fingerprint,NEW.ended_at_utc);
  END IF;
  RETURN NEW;
END
$capture$;
CREATE TRIGGER capture_end_0298 BEFORE INSERT ON app_private.personal_target_merge_end_events_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.capture_end_0298();

DO $seed$
DECLARE c record; preview record; imported record; first_id uuid; second_id uuid; pair_preview uuid; generation uuid;
  csv_request uuid:=gen_random_uuid(); activation uuid:=gen_random_uuid(); dispatch uuid:=gen_random_uuid();
  rows_json jsonb:='[
    {"target_type":"person","display_name":"0298 Imported First","phone":"+1 312 555 0298","email":"pair-0298@example.test"},
    {"target_type":"person","display_name":"0298 Imported Second","phone":"+1 312 555 0298","email":"pair-0298@example.test"}
  ]'::jsonb;
  actions jsonb:='["create_separate","create_separate"]'::jsonb;
  known_contact text; unknown_contact text; code text; pending uuid; stage_request uuid; links jsonb; result jsonb;
BEGIN
  IF (SELECT count(*) FROM scope_0298)<>2 THEN RAISE EXCEPTION '0298 two real personal identities required'; END IF;
  FOR c IN SELECT * FROM scope_0298 ORDER BY label LOOP
    PERFORM app_data.select_personal_project_context(c.issuer,c.subject,c.project_id);
    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(c.issuer,c.subject,c.project_id,rows_json);
    IF preview.hinted_rows IS DISTINCT FROM ARRAY[1,2] THEN RAISE EXCEPTION '0298 expected duplicate import hints'; END IF;
    SELECT * INTO STRICT imported FROM app_data.confirm_personal_target_csv_import_v1(c.issuer,c.subject,c.project_id,
      preview.preview_id,csv_request,rows_json,actions);
    IF imported.outcome<>'confirmed' OR imported.created_count<>2 OR jsonb_array_length(imported.created_targets)<>2
    THEN RAISE EXCEPTION '0298 actual CSV import failed'; END IF;
    INSERT INTO imports_0298 VALUES(c.label,preview.preview_id,csv_request,imported.created_targets,rows_json,actions);
    first_id:=(imported.created_targets->0->>'target_id')::uuid;
    second_id:=(imported.created_targets->1->>'target_id')::uuid;
    SELECT preview_id INTO STRICT pair_preview FROM app_data.preview_personal_target_pair_v1(c.issuer,c.subject,c.project_id,first_id,second_id);
    generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
      activation,pair_preview,first_id,first_id,second_id,first_id);

    known_contact:='0298-'||c.app_user_id||'-known';
    links:=jsonb_build_array(jsonb_build_object('targetId',first_id,'targetType','person','responseLevel',1,
      'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true));
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,known_contact||'-submit',1,
      'contact.submit.v1','0298-device',known_contact,0,jsonb_build_object('contactId',known_contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0298 known',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
    IF code<>'accepted' THEN RAISE EXCEPTION '0298 known contact rejected: %',code; END IF;
    PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,first_id,
      1,1,'active','0298 known project','progress_update',NULL,'0298-known-project',NULL);

    unknown_contact:='0298-'||c.app_user_id||'-unknown';
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,unknown_contact||'-submit',1,
      'contact.submit.v1','0298-device',unknown_contact,0,jsonb_build_object('contactId',unknown_contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0298 unknown',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
    IF code<>'accepted' THEN RAISE EXCEPTION '0298 unknown contact rejected: %',code; END IF;
    stage_request:=gen_random_uuid();
    pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
      stage_request,generation,unknown_contact,1,2,'yes',false,true);
    INSERT INTO pending_0298 VALUES(c.label,'contact',pending,generation,stage_request);
    stage_request:=gen_random_uuid();
    SELECT pending_fact_id INTO STRICT pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
      c.app_user_id,c.workspace_id,c.project_id,stage_request,generation,2,'paused','0298 pending project','progress_update',NULL);
    INSERT INTO pending_0298 VALUES(c.label,'project',pending,generation,stage_request);

    INSERT INTO terminal_0298 VALUES(c.label,generation,first_id,second_id,pair_preview,activation,dispatch,NULL,known_contact,unknown_contact);
    UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
    WHERE promotion_target_id IN (first_id,second_id);
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,dispatch) d;
    IF jsonb_array_length(result) IS DISTINCT FROM 1 OR result->0->>'unit_kind'<>'generation'
      OR (result->0->>'unit_id')::uuid<>generation OR result->0->>'outcome'<>'expired'
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,dispatch) IS NOT TRUE
    THEN RAISE EXCEPTION '0298 actual retention dispatch failed: %',result; END IF;
    UPDATE terminal_0298 SET dispatch_result=result WHERE label=c.label;
  END LOOP;
END
$seed$;
DROP TRIGGER capture_end_0298 ON app_private.personal_target_merge_end_events_v1;
DROP FUNCTION pg_temp.capture_end_0298();
