-- Missing required link fields must return the same validation result as invalid values.
CREATE OR REPLACE FUNCTION app_data.contact_target_link_error(
  trusted_app_user_id uuid,
  trusted_workspace_id uuid,
  trusted_project_id uuid,
  target_links jsonb
)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, app_data
AS $function$
DECLARE
  link jsonb;
  target_id_text text;
  target_id_value uuid;
  target_row app_data.promotion_targets%ROWTYPE;
  seen_target_ids uuid[] := ARRAY[]::uuid[];
  response_text text;
  response_value integer;
BEGIN
  IF jsonb_typeof(target_links) <> 'array' THEN
    RETURN 'invalid_target_links';
  END IF;
  FOR link IN SELECT value FROM jsonb_array_elements(target_links)
  LOOP
    IF jsonb_typeof(link) <> 'object' THEN
      RETURN 'invalid_target_link';
    END IF;
    -- Keep profile fields out of snapshots. The legacy 0114 UUID hint never determines generation membership.
    IF link - ARRAY['targetId', 'targetType', 'responseLevel', 'followUpConsent',
      'institutionRepresentativeConfirmed', 'confirmStageZero', 'mergeGenerationId'] <> '{}'::jsonb
      OR link->>'mergeGenerationId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      RETURN 'invalid_target_link';
    END IF;
    target_id_text := link->>'targetId';
    IF target_id_text IS NULL OR target_id_text !~*
      '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    THEN
      RETURN 'invalid_target_id';
    END IF;
    target_id_value := target_id_text::uuid;
    IF target_id_value = ANY(seen_target_ids) THEN
      RETURN 'duplicate_contact_target';
    END IF;
    seen_target_ids := array_append(seen_target_ids, target_id_value);

    IF link->>'targetType' IS NULL OR link->>'targetType' NOT IN ('person', 'institution')
      OR link->>'followUpConsent' IS NULL OR link->>'followUpConsent' NOT IN (
        'yes', 'no', 'unknown', 'refused', 'not_applicable'
      )
      OR jsonb_typeof(link->'institutionRepresentativeConfirmed') IS DISTINCT FROM 'boolean'
      OR jsonb_typeof(link->'confirmStageZero') IS DISTINCT FROM 'boolean'
    THEN
      RETURN 'invalid_target_link';
    END IF;
    IF link->'responseLevel' IS NOT NULL
      AND jsonb_typeof(link->'responseLevel') <> 'null'
    THEN
      response_text := link->>'responseLevel';
      IF jsonb_typeof(link->'responseLevel') <> 'number' OR response_text !~ '^[0-4]$' THEN
        RETURN 'invalid_target_response_level';
      END IF;
      response_value := response_text::integer;
    ELSE
      response_value := NULL;
    END IF;

    SELECT * INTO target_row
    FROM app_data.promotion_targets AS candidate
    WHERE candidate.promotion_target_id = target_id_value
      AND candidate.workspace_id = trusted_workspace_id
      AND candidate.status = 'active';
    IF NOT FOUND OR NOT EXISTS (
      SELECT 1
      FROM app_data.promotion_target_assignments AS assignment_row
      WHERE assignment_row.promotion_target_id = target_id_value
        AND assignment_row.app_user_id = trusted_app_user_id
        AND assignment_row.ended_at IS NULL
    ) THEN
      RETURN 'target_forbidden';
    END IF;
    IF target_row.target_type <> link->>'targetType' THEN
      RETURN 'target_type_mismatch';
    END IF;
    IF target_row.target_type = 'person'
      AND (link->>'institutionRepresentativeConfirmed')::boolean
    THEN
      RETURN 'person_representative_confirmation_forbidden';
    END IF;
    IF target_row.target_type = 'institution'
      AND response_value IS NOT NULL
      AND NOT (link->>'institutionRepresentativeConfirmed')::boolean
    THEN
      RETURN 'institution_response_requires_representative';
    END IF;
    IF NOT EXISTS (
      SELECT 1
      FROM app_data.promotion_target_project_relationships AS relation_row
      WHERE relation_row.promotion_target_id = target_id_value
        AND relation_row.project_id = trusted_project_id
    ) AND NOT (link->>'confirmStageZero')::boolean THEN
      RETURN 'target_project_confirmation_required';
    END IF;
  END LOOP;
  RETURN NULL;
END
$function$;
