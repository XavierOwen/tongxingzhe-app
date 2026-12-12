-- Visibility, stored answers and sync documents all use the original question ID.
DO $answer_ids$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  anchor text;
  replacement text;
  revised_source text;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.questionnaire_answer_errors(uuid,jsonb,boolean)'::regprocedure,
    'app_data.apply_contact_submit_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_revise_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_conflict_resolution_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    IF original.proname = 'questionnaire_answer_errors' THEN
      anchor := '  visible_ids := app_data.questionnaire_visible_question_ids(';
      replacement := $new$  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(submitted_answers) AS a(answer)
    WHERE jsonb_typeof(answer) = 'object' AND (
      jsonb_typeof(answer->'questionId') NOT IN ('string','null')
      OR answer->>'questionId' <> btrim(answer->>'questionId')
    )
  ) THEN
    RETURN ARRAY['invalid_question_id:?'];
  END IF;
$new$ || anchor;
    ELSE
      -- The v2 contact writers validate before replay. Keep the original envelope checks
      -- and require the same accepted answers on the historical revision, not the latest one.
      anchor := 'IF cardinality(validation_errors) > 0 THEN';
      replacement := $new$IF cardinality(validation_errors) > 0 AND NOT (
      validation_errors[1] = 'invalid_question_id:?' AND EXISTS (
        SELECT 1 FROM app_data.processed_commands AS processed
        JOIN app_data.change_feed AS feed ON feed.cursor_token = processed.server_cursor
        JOIN app_data.contact_revisions AS revision ON revision.contact_id = feed.aggregate_id
          AND revision.revision_number = feed.revision_number
        WHERE processed.app_user_id = trusted_app_user_id AND processed.command_id = client_command_id
          AND processed.protocol_version = client_protocol_version AND processed.command_type = client_command_type
          AND processed.device_id = client_device_id AND processed.aggregate_id = client_aggregate_id
          AND processed.result_code = 'accepted' AND revision.snapshot->'answers' = typed_payload->'answers'
        FOR KEY SHARE OF processed
      )
    ) THEN$new$;
    END IF;
    IF length(original.prosrc) - length(replace(original.prosrc,anchor,'')) <> length(anchor) THEN
      RAISE EXCEPTION '0215 answer ID check drift: %',target;
    END IF;
    revised_source := replace(original.prosrc,anchor,replacement);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid),original.prosrc,revised_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated WHERE updated.oid = original.oid AND updated.prosrc = revised_source
        AND to_jsonb(updated) - ARRAY['prosrc','proargdefaults'] = to_jsonb(original) - ARRAY['prosrc','proargdefaults']
        AND pg_get_expr(updated.proargdefaults,0) IS NOT DISTINCT FROM pg_get_expr(original.proargdefaults,0)
    ) THEN
      RAISE EXCEPTION '0215 questionnaire writer metadata drift: %',target;
    END IF;
  END LOOP;
END
$answer_ids$;
