-- Run inside the caller's transaction. All identities and contact values are synthetic.
CREATE TEMP TABLE scope_0278 AS
SELECT labels.label, c.app_user_id, c.workspace_id, c.project_id, gen_random_uuid() AS cycle, labels.label AS subject
FROM (VALUES ('due'), ('control')) labels(label)
CROSS JOIN LATERAL app_data.bootstrap_personal_context(
  'https://synthetic-0278.example.test', labels.label
) c;

CREATE TEMP TABLE import_0278(label text,preview_id uuid,request_id uuid,created_targets jsonb,requested_rows jsonb,actions jsonb);
CREATE TEMP TABLE stale_import_0278(label text,preview_id uuid,request_id uuid,requested_rows jsonb,actions jsonb);
CREATE TEMP TABLE abandoned_0278(label text,preview_id uuid);
CREATE TEMP TABLE pair_0278(label text,preview_id uuid);
CREATE TEMP TABLE exports_0278(label text,event_id uuid,target_count int);
CREATE TEMP TABLE ended_0278(label text,assignment_id uuid,target_id uuid,ended_at timestamptz);

INSERT INTO app_data.user_current_projects(app_user_id,project_id)
SELECT app_user_id,project_id FROM scope_0278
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
    {"target_type":"person","display_name":"0278 Synthetic First","phone":"+1 312 555 0278","email":"pair-0278@example.test"},
    {"target_type":"person","display_name":"0278 Synthetic Second","phone":"+1 312 555 0278","email":"pair-0278@example.test"}
  ]'::jsonb;
  shared_request uuid := gen_random_uuid();
  shared_stale_request uuid := gen_random_uuid();
  changed_rows jsonb := jsonb_set(rows_json,'{0,display_name}','"0278 Synthetic Changed"');
  first_id uuid;
  second_id uuid;
  assignment uuid;
  ended timestamptz;
BEGIN
  IF (SELECT count(DISTINCT app_user_id) FROM scope_0278)<>2
    OR (SELECT count(DISTINCT workspace_id) FROM scope_0278)<>2
    OR (SELECT count(DISTINCT project_id) FROM scope_0278)<>2
    OR (SELECT count(*) FROM scope_0278 s JOIN app_data.app_users u USING(app_user_id) WHERE u.status='active')<>2
  THEN RAISE EXCEPTION '0278 independent active contexts required'; END IF;
  FOR actor IN SELECT * FROM scope_0278 ORDER BY label LOOP
    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,rows_json);
    IF preview.hinted_rows IS DISTINCT FROM ARRAY[1,2] THEN RAISE EXCEPTION '0278 expected two duplicate hints'; END IF;
    SELECT * INTO STRICT confirmation FROM app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,preview.preview_id,
      shared_request,rows_json,'["create_separate","create_separate"]'::jsonb);
    IF confirmation.outcome<>'confirmed' OR confirmation.created_count<>2
      OR jsonb_array_length(confirmation.created_targets)<>2
    THEN RAISE EXCEPTION '0278 import failed'; END IF;
    INSERT INTO import_0278 VALUES(actor.label,preview.preview_id,shared_request,confirmation.created_targets,rows_json,'["create_separate","create_separate"]'::jsonb);
    first_id:=(confirmation.created_targets->0->>'target_id')::uuid;
    second_id:=(confirmation.created_targets->1->>'target_id')::uuid;
    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,rows_json);
    IF preview.hinted_rows IS DISTINCT FROM ARRAY[1,2] THEN RAISE EXCEPTION '0278 abandoned preview missing hints'; END IF;
    INSERT INTO abandoned_0278 VALUES(actor.label,preview.preview_id);

    SELECT * INTO STRICT preview FROM app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,rows_json);
    SELECT * INTO STRICT confirmation FROM app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,preview.preview_id,
      shared_stale_request,changed_rows,'["create_separate","create_separate"]'::jsonb);
    IF confirmation.outcome IS DISTINCT FROM 'stale_preview' OR confirmation.created_count<>0
      OR confirmation.created_targets IS DISTINCT FROM '[]'::jsonb
    THEN RAISE EXCEPTION '0278 expected real stale import confirmation'; END IF;
    INSERT INTO stale_import_0278 VALUES(actor.label,preview.preview_id,shared_stale_request,changed_rows,'["create_separate","create_separate"]'::jsonb);

    artifact:=app_data.prepare_personal_target_pii_export_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,clock_timestamp()-interval '1 minute');
    document:=convert_from(artifact,'UTF8')::jsonb;
    IF jsonb_array_length(document->'targets') IS DISTINCT FROM 2 OR NOT EXISTS (
      SELECT FROM app_private.personal_target_pii_export_events e
      WHERE e.export_event_id=(document->>'export_event_id')::uuid
        AND e.actor_app_user_id=actor.app_user_id AND e.workspace_id=actor.workspace_id
        AND e.target_count=2 AND e.byte_count=octet_length(artifact) AND e.result='prepared'
    ) THEN RAISE EXCEPTION '0278 export evidence invalid'; END IF;
    INSERT INTO exports_0278 VALUES(actor.label,(document->>'export_event_id')::uuid,2);
    artifact:=NULL;
    document:=NULL;

    SELECT * INTO STRICT pair_result FROM app_data.preview_personal_target_pair_v1(
      'https://synthetic-0278.example.test',actor.subject,actor.project_id,first_id,second_id);
    IF pair_result.phone_match IS DISTINCT FROM true OR pair_result.email_match IS DISTINCT FROM true
      OR NOT EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts
        WHERE preview_id=pair_result.preview_id AND workspace_id=actor.workspace_id)
    THEN RAISE EXCEPTION '0278 pair preview evidence invalid'; END IF;
    INSERT INTO pair_0278 VALUES(actor.label,pair_result.preview_id);

    SELECT assignment_id INTO STRICT assignment FROM app_data.promotion_target_assignments
    WHERE promotion_target_id=first_id AND app_user_id=actor.app_user_id AND ended_at IS NULL;
    ended:=app_data.end_personal_target_assignment_v1(actor.app_user_id,actor.workspace_id,actor.project_id,assignment);
    IF ended IS NULL OR NOT EXISTS (
      SELECT FROM app_private.personal_target_assignment_end_events_v1 e
      JOIN app_data.promotion_target_assignments a USING(assignment_id)
      WHERE e.assignment_id=assignment AND e.actor_app_user_id=actor.app_user_id
        AND e.workspace_id=actor.workspace_id AND e.project_id=actor.project_id
        AND e.ended_at_utc=ended AND a.ended_at=ended AND a.promotion_target_id=first_id
    ) THEN RAISE EXCEPTION '0278 assignment end evidence invalid'; END IF;
    INSERT INTO ended_0278 VALUES(actor.label,assignment,first_id,ended);
  END LOOP;
END
$seed$;
