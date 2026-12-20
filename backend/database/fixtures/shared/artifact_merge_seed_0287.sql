-- Run inside the caller's transaction. All identities and contact values are synthetic.
CREATE TEMP TABLE scope_0287 AS
SELECT labels.label, c.app_user_id, c.workspace_id, c.project_id, gen_random_uuid() AS cycle, labels.label AS subject
FROM (VALUES ('due'), ('control')) labels(label)
CROSS JOIN LATERAL app_data.bootstrap_personal_context(
  'https://synthetic-0287.example.test', labels.label
) c;

CREATE TEMP TABLE import_0287(label text,preview_id uuid,request_id uuid,created_targets jsonb,requested_rows jsonb,actions jsonb);
CREATE TEMP TABLE stale_import_0287(label text,preview_id uuid,request_id uuid,requested_rows jsonb,actions jsonb);
CREATE TEMP TABLE abandoned_0287(label text,preview_id uuid);
CREATE TEMP TABLE pair_0287(label text,preview_id uuid);
CREATE TEMP TABLE exports_0287(label text,event_id uuid,target_count int);
CREATE TEMP TABLE merges_0287(label text,generation_id uuid,request_id uuid,first_target uuid,second_target uuid);
CREATE TEMP TABLE dispatch_0287(label text,request_id uuid,result jsonb);

INSERT INTO app_data.user_current_projects(app_user_id,project_id)
SELECT app_user_id,project_id FROM scope_0287
ON CONFLICT (app_user_id) DO UPDATE SET project_id=excluded.project_id;

DO $seed$
DECLARE
  actor record;
  preview record;
  confirmation record;
  pair_result record;
  artifact bytea;
  document jsonb;
  rows_json jsonb := '[
    {"target_type":"person","display_name":"0287 Synthetic First","phone":"+1 312 555 0287","email":"pair-0287@example.test"},
    {"target_type":"person","display_name":"0287 Synthetic Second","phone":"+1 312 555 0287","email":"pair-0287@example.test"}
  ]'::jsonb;
  shared_request uuid := gen_random_uuid();
  shared_stale_request uuid := gen_random_uuid();
  changed_rows jsonb := jsonb_set(rows_json,'{0,display_name}','"0287 Synthetic Changed"');
  first_id uuid;
  second_id uuid;
  activation uuid:=gen_random_uuid();
  dispatch_request uuid:=gen_random_uuid();
  generation uuid;
  dispatch_result jsonb;
BEGIN
  IF (SELECT count(DISTINCT app_user_id) FROM scope_0287)<>2
    OR (SELECT count(DISTINCT workspace_id) FROM scope_0287)<>2
    OR (SELECT count(DISTINCT project_id) FROM scope_0287)<>2
    OR (SELECT count(*) FROM scope_0287 s JOIN app_data.app_users u USING(app_user_id) WHERE u.status='active')<>2
  THEN RAISE EXCEPTION '0287 independent active contexts required'; END IF;
  FOR actor IN SELECT * FROM scope_0287 ORDER BY label LOOP
    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,rows_json);
    IF preview.hinted_rows IS DISTINCT FROM ARRAY[1,2] THEN RAISE EXCEPTION '0287 expected two duplicate hints'; END IF;
    SELECT * INTO STRICT confirmation FROM app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,preview.preview_id,
      shared_request,rows_json,'["create_separate","create_separate"]'::jsonb);
    IF confirmation.outcome<>'confirmed' OR confirmation.created_count<>2
      OR jsonb_array_length(confirmation.created_targets)<>2
    THEN RAISE EXCEPTION '0287 import failed'; END IF;
    INSERT INTO import_0287 VALUES(actor.label,preview.preview_id,shared_request,confirmation.created_targets,rows_json,'["create_separate","create_separate"]'::jsonb);
    first_id:=(confirmation.created_targets->0->>'target_id')::uuid;
    second_id:=(confirmation.created_targets->1->>'target_id')::uuid;
    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,rows_json);
    IF preview.hinted_rows IS DISTINCT FROM ARRAY[1,2] THEN RAISE EXCEPTION '0287 abandoned preview missing hints'; END IF;
    INSERT INTO abandoned_0287 VALUES(actor.label,preview.preview_id);

    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,rows_json);
    SELECT * INTO STRICT confirmation FROM app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,preview.preview_id,
      shared_stale_request,changed_rows,'["create_separate","create_separate"]'::jsonb);
    IF confirmation.outcome IS DISTINCT FROM 'stale_preview' OR confirmation.created_count<>0
      OR confirmation.created_targets IS DISTINCT FROM '[]'::jsonb
    THEN RAISE EXCEPTION '0287 expected real stale import confirmation'; END IF;
    INSERT INTO stale_import_0287 VALUES(actor.label,preview.preview_id,shared_stale_request,changed_rows,'["create_separate","create_separate"]'::jsonb);

    artifact:=app_data.prepare_personal_target_pii_export_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,clock_timestamp()-interval '1 minute');
    document:=convert_from(artifact,'UTF8')::jsonb;
    IF jsonb_array_length(document->'targets') IS DISTINCT FROM 2 OR NOT EXISTS (
      SELECT FROM app_private.personal_target_pii_export_events e
      WHERE e.export_event_id=(document->>'export_event_id')::uuid
        AND e.actor_app_user_id=actor.app_user_id AND e.workspace_id=actor.workspace_id
        AND e.target_count=2 AND e.byte_count=octet_length(artifact) AND e.result='prepared'
    ) THEN RAISE EXCEPTION '0287 export evidence invalid'; END IF;
    INSERT INTO exports_0287 VALUES(actor.label,(document->>'export_event_id')::uuid,2);
    artifact:=NULL;
    document:=NULL;

    SELECT * INTO STRICT pair_result FROM app_data.preview_personal_target_pair_v1(
      'https://synthetic-0287.example.test',actor.subject,actor.project_id,first_id,second_id);
    IF pair_result.phone_match IS DISTINCT FROM true OR pair_result.email_match IS DISTINCT FROM true
      OR NOT EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts
        WHERE preview_id=pair_result.preview_id AND workspace_id=actor.workspace_id)
    THEN RAISE EXCEPTION '0287 pair preview evidence invalid'; END IF;
    INSERT INTO pair_0287 VALUES(actor.label,pair_result.preview_id);

    generation:=app_private.activate_personal_target_merge_generation_v2(actor.app_user_id,actor.project_id,
      activation,pair_result.preview_id,first_id,first_id,second_id,first_id);
    INSERT INTO merges_0287 VALUES(actor.label,generation,activation,first_id,second_id);
    -- Only synthetic creation times are aged to drive the actual retention writer.
    UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
    WHERE promotion_target_id IN (first_id,second_id);
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO STRICT dispatch_result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(actor.app_user_id,actor.workspace_id,actor.project_id,dispatch_request) d;
    IF jsonb_array_length(dispatch_result) IS DISTINCT FROM 1
      OR NOT EXISTS (SELECT FROM jsonb_array_elements(dispatch_result) e WHERE e->>'outcome'='expired')
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(actor.app_user_id,dispatch_request) IS DISTINCT FROM true
      OR (SELECT count(*) FROM app_data.promotion_targets WHERE promotion_target_id IN (first_id,second_id)
        AND status='anonymized')<>2
    THEN RAISE EXCEPTION '0287 actual retention dispatch failed: %',dispatch_result; END IF;
    INSERT INTO dispatch_0287 VALUES(actor.label,dispatch_request,dispatch_result);
  END LOOP;
END
$seed$;
