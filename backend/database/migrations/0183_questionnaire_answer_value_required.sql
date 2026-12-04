-- A missing JSON key is SQL NULL, not the explicit JSON null rejected by the type checks.
DO $answer_value$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  old_branch text := $anchor$    IF question_row.question_type = 'boolean' THEN$anchor$;
  checked_branch text := $replacement$    IF answer_value IS NULL THEN
      errors := array_append(errors, 'answer_value_invalid:' || question_id_value);
      CONTINUE;
    END IF;

    IF question_row.question_type = 'boolean' THEN$replacement$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.questionnaire_answer_errors_v1(uuid,jsonb,boolean)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc, old_branch, '')) <> length(old_branch) THEN
    RAISE EXCEPTION '0183 questionnaire answer validation drift';
  END IF;
  source := replace(original.prosrc, old_branch, checked_branch);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - ARRAY['prosrc', 'proargdefaults']
        = to_jsonb(original) - ARRAY['prosrc', 'proargdefaults']
      -- Deparsing the renamed function moves the DEFAULT expression's parser offset.
      AND regexp_replace(changed.proargdefaults::text, ':location -?[0-9]+', ':location 0', 'g')
        = regexp_replace(original.proargdefaults::text, ':location -?[0-9]+', ':location 0', 'g')
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0183 questionnaire answer validator metadata drift';
  END IF;
END
$answer_value$;

-- Preserve exact old draft replays without bypassing the original envelope checks.
DO $draft_replay$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  old_validation text := $anchor$DECLARE
  validation_errors text[];
BEGIN
  validation_errors := app_data.questionnaire_answer_errors($anchor$;
  replay_validation text := $replacement$DECLARE
  validation_errors text[];
BEGIN
  IF EXISTS (
    SELECT 1 FROM app_data.processed_commands AS processed
    JOIN app_data.change_feed AS feed
      ON feed.cursor_token = processed.server_cursor
      AND feed.app_user_id = processed.app_user_id
    WHERE processed.app_user_id = trusted_app_user_id
      AND processed.command_id = client_command_id
      AND processed.result_code = 'accepted'
      AND processed.protocol_version = client_protocol_version
      AND processed.command_type = client_command_type
      AND processed.device_id = client_device_id
      AND processed.aggregate_id = client_aggregate_id
      AND feed.change_type = 'draft.upserted'
      AND feed.revision_number = client_base_revision + 1
      AND feed.change_payload - ARRAY['serverRevision', 'sourceDeviceId'] = typed_payload
  ) THEN
    RETURN QUERY SELECT * FROM app_data.apply_draft_upsert(
      trusted_app_user_id, client_command_id, client_protocol_version,
      client_command_type, client_device_id, client_aggregate_id,
      client_base_revision, typed_payload
    );
    RETURN;
  END IF;
  validation_errors := app_data.questionnaire_answer_errors($replacement$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.apply_draft_upsert_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc, old_validation, '')) <> length(old_validation) THEN
    RAISE EXCEPTION '0183 questionnaire draft validation drift';
  END IF;
  source := replace(original.prosrc, old_validation, replay_validation);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0183 questionnaire draft replay metadata drift';
  END IF;
END
$draft_replay$;
