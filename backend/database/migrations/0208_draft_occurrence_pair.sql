-- A draft can omit the occurrence, but a new partial instant/zone pair cannot be used.
DO $draft_occurrence$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  declaration_anchor constant text := '  existing_revision integer;';
  lookup_anchor constant text := $lookup$  SELECT current_revision, workspace_id, project_id, questionnaire_version_id
    INTO existing_revision, existing_workspace_id, existing_project_id,
      existing_questionnaire_version_id$lookup$;
  write_anchor constant text := '  accepted_revision := client_base_revision + 1;';
  guard constant text := $guard$  IF ((typed_payload->>'occurredAtUtc' IS NULL) <> (typed_payload->>'occurredTimeZone' IS NULL))
    AND (
      NULLIF(typed_payload->'occurredAtUtc', 'null'::jsonb) IS DISTINCT FROM NULLIF(existing_content->'occurredAtUtc', 'null'::jsonb)
      OR NULLIF(typed_payload->'occurredTimeZone', 'null'::jsonb) IS DISTINCT FROM NULLIF(existing_content->'occurredTimeZone', 'null'::jsonb)
    )
  THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'draft occurrence requires both time and time zone';
  END IF;

$guard$;
  anchor text;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.apply_draft_upsert(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  FOREACH anchor IN ARRAY ARRAY[declaration_anchor, lookup_anchor, write_anchor] LOOP
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0208 draft occurrence writer drift';
    END IF;
  END LOOP;
  revised_source := replace(original.prosrc, declaration_anchor, declaration_anchor || E'\n  existing_content jsonb;');
  revised_source := replace(revised_source, lookup_anchor,
    $lookup$  SELECT current_revision, workspace_id, project_id, questionnaire_version_id, content
    INTO existing_revision, existing_workspace_id, existing_project_id,
      existing_questionnaire_version_id, existing_content$lookup$);
  revised_source := replace(revised_source, write_anchor, guard || write_anchor);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0208 draft occurrence writer metadata drift';
  END IF;
END
$draft_occurrence$;
