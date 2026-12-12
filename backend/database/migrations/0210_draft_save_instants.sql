-- Use the existing explicit-instant parser for draft save metadata as well as contact occurrences.
DO $draft_save_instants$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  declaration_anchor constant text := '  payload_created_at timestamptz;';
  lookup_anchor constant text := $lookup$  SELECT current_revision, workspace_id, project_id, questionnaire_version_id, content, created_at_utc
    INTO existing_revision, existing_workspace_id, existing_project_id,
      existing_questionnaire_version_id, existing_content, existing_created_at$lookup$;
  write_anchor constant text := '  accepted_revision := client_base_revision + 1;';
  created_anchor constant text := $cast$    payload_created_at := (typed_payload->>'createdAtUtc')::timestamptz;$cast$;
  updated_anchor constant text := $cast$    (typed_payload->>'updatedAtUtc')::timestamptz,$cast$;
  update_stamp constant text := $stamp$  BEGIN
    payload_updated_at := app_private.contact_occurrence_instant_v1(typed_payload->>'updatedAtUtc');
  EXCEPTION WHEN invalid_parameter_value THEN
    -- Deletion updates the projection separately, so only active drafts can reuse it.
    IF existing_revision IS NULL OR existing_deleted_at IS NOT NULL OR
      (typed_payload->'updatedAtUtc')::text IS DISTINCT FROM (existing_content->'updatedAtUtc')::text
    THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'draft save requires an explicit updated timestamp';
    END IF;
    payload_updated_at := existing_updated_at;
  END;

$stamp$;
  anchor text;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.apply_draft_upsert(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  FOREACH anchor IN ARRAY ARRAY[declaration_anchor, lookup_anchor, write_anchor, created_anchor, updated_anchor] LOOP
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0210 draft instant writer drift';
    END IF;
  END LOOP;
  revised_source := replace(original.prosrc, declaration_anchor, declaration_anchor ||
    E'\n  existing_updated_at timestamptz;\n  existing_deleted_at timestamptz;\n  payload_updated_at timestamptz;');
  revised_source := replace(revised_source, lookup_anchor,
    $lookup$  SELECT current_revision, workspace_id, project_id, questionnaire_version_id, content, created_at_utc,
      updated_at_utc, deleted_at_utc
    INTO existing_revision, existing_workspace_id, existing_project_id,
      existing_questionnaire_version_id, existing_content, existing_created_at, existing_updated_at, existing_deleted_at$lookup$);
  revised_source := replace(revised_source, created_anchor,
    $cast$    payload_created_at := app_private.contact_occurrence_instant_v1(typed_payload->>'createdAtUtc');$cast$);
  revised_source := replace(revised_source, updated_anchor, '    payload_updated_at,');
  revised_source := replace(revised_source, write_anchor, update_stamp || write_anchor);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0210 draft instant writer metadata drift';
  END IF;
END
$draft_save_instants$;
