-- A missing array otherwise becomes [] before the revision writer can distinguish an explicit clear.
DO $answer_array$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  anchor text;
  replacement text;
  revised_source text;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.questionnaire_answer_errors(uuid,jsonb,boolean)'::regprocedure,
    'app_data.apply_contact_revise_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_conflict_resolution_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    IF original.proname = 'questionnaire_answer_errors' THEN
      anchor := $old$IF jsonb_typeof(submitted_answers) <> 'array' THEN$old$;
      replacement := $new$IF jsonb_typeof(submitted_answers) IS DISTINCT FROM 'array' THEN$new$;
    ELSE
      -- The v2 writers validate before their existing envelope and duplicate checks.
      -- Only an already accepted command can still reach those checks without an array.
      anchor := 'IF version_id IS NOT NULL THEN';
      replacement := $new$IF version_id IS NOT NULL AND NOT (
    typed_payload->'answers' IS NULL AND EXISTS (
      SELECT 1 FROM app_data.processed_commands AS processed
      WHERE processed.app_user_id = trusted_app_user_id AND processed.command_id = client_command_id
        AND processed.command_type = client_command_type AND processed.protocol_version = client_protocol_version
        AND processed.device_id = client_device_id AND processed.aggregate_id = client_aggregate_id
        AND processed.result_code = 'accepted'
      FOR KEY SHARE
    )
  ) THEN$new$;
    END IF;

    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0212 questionnaire answer array check drift: %',target;
    END IF;
    revised_source := replace(original.prosrc,anchor,replacement);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid),original.prosrc,revised_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated
      WHERE updated.oid = original.oid AND updated.prosrc = revised_source
        AND to_jsonb(updated) - ARRAY['prosrc','proargdefaults'] = to_jsonb(original) - ARRAY['prosrc','proargdefaults']
        AND pg_get_expr(updated.proargdefaults,0) IS NOT DISTINCT FROM pg_get_expr(original.proargdefaults,0)
    ) THEN
      RAISE EXCEPTION '0212 questionnaire writer metadata drift: %',target;
    END IF;
  END LOOP;
END
$answer_array$;
