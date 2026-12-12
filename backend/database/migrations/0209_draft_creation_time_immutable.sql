-- The JSON returned to other devices must respect the draft's fixed creation time.
DO $draft_created$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  declaration_anchor constant text := '  existing_content jsonb;';
  lookup_anchor constant text := $lookup$  SELECT current_revision, workspace_id, project_id, questionnaire_version_id, content
    INTO existing_revision, existing_workspace_id, existing_project_id,
      existing_questionnaire_version_id, existing_content$lookup$;
  write_anchor constant text := '  accepted_revision := client_base_revision + 1;';
  cast_anchor constant text := $cast$    (typed_payload->>'createdAtUtc')::timestamptz,$cast$;
  guard constant text := $guard$  IF existing_revision IS NOT NULL
    AND (typed_payload->'createdAtUtc')::text IS NOT DISTINCT FROM (existing_content->'createdAtUtc')::text
  THEN
    -- An unchanged old timestamp must not be reinterpreted in a different session time zone.
    payload_created_at := existing_created_at;
  ELSE
    payload_created_at := (typed_payload->>'createdAtUtc')::timestamptz;
    IF existing_revision IS NOT NULL AND payload_created_at IS DISTINCT FROM existing_created_at THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'draft creation time cannot change';
    END IF;
  END IF;

$guard$;
  anchor text;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.apply_draft_upsert(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  FOREACH anchor IN ARRAY ARRAY[declaration_anchor, lookup_anchor, write_anchor, cast_anchor] LOOP
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0209 draft creation time writer drift';
    END IF;
  END LOOP;
  revised_source := replace(original.prosrc, declaration_anchor,
    declaration_anchor || E'\n  existing_created_at timestamptz;\n  payload_created_at timestamptz;');
  revised_source := replace(revised_source, lookup_anchor,
    $lookup$  SELECT current_revision, workspace_id, project_id, questionnaire_version_id, content, created_at_utc
    INTO existing_revision, existing_workspace_id, existing_project_id,
      existing_questionnaire_version_id, existing_content, existing_created_at$lookup$);
  revised_source := replace(revised_source, write_anchor, guard || write_anchor);
  revised_source := replace(revised_source, cast_anchor, '    payload_created_at,');
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0209 draft creation time writer metadata drift';
  END IF;
END
$draft_created$;
