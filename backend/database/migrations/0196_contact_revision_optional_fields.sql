-- Old snapshots can omit optional fields that newer writers send as JSON null.
CREATE OR REPLACE FUNCTION app_data.contact_revision_comparison_value(
  snapshot jsonb,
  field_name text
)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
STRICT
SET search_path = pg_catalog, app_data
AS $function$
  SELECT CASE field_name
    WHEN 'occurredAt' THEN jsonb_build_array(
      regexp_replace(snapshot->>'occurredAtUtc',
        '(\.[0-9]*[1-9])0+Z$|\.0+Z$', E'\\1Z'),
      snapshot->'occurredTimeZone'
    )
    WHEN 'channel' THEN jsonb_build_array(
      snapshot->'channel', snapshot->'channelDetail'
    )
    WHEN 'location' THEN jsonb_build_array(
      snapshot->'location', snapshot->'locationSource'
    )
    WHEN 'reachCount' THEN snapshot->'reachCount'
    WHEN 'interestLevel' THEN snapshot->'interestLevel'
    WHEN 'answers' THEN COALESCE(
      (
        SELECT jsonb_object_agg(
          answer->>'questionId',
          '{"stateReason":null}'::jsonb || CASE
            WHEN answer->>'type' = 'multi_choice' AND answer->>'state' = 'answered'
              AND jsonb_typeof(answer->'value') = 'array'
              THEN jsonb_set(answer - 'questionId', '{value}', (
                SELECT COALESCE(jsonb_agg(selected.value ORDER BY selected.value), '[]'::jsonb)
                FROM jsonb_array_elements(answer->'value') AS selected(value)
              ))
            ELSE answer - 'questionId'
          END
          ORDER BY answer->>'questionId'
        )
        FROM jsonb_array_elements(
          COALESCE(
            snapshot->'_questionnaireAnswersV2',
            snapshot->'answers',
            '[]'::jsonb
          )
        ) AS answer_row(answer)
      ),
      '{}'::jsonb
    )
    WHEN 'targetLinks' THEN COALESCE(
      (
        SELECT jsonb_object_agg(
          link->>'targetId',
          '{"responseLevel":null}'::jsonb || (link - 'targetId')
          ORDER BY link->>'targetId'
        )
        FROM jsonb_array_elements(
          COALESCE(snapshot->'targetLinks', '[]'::jsonb)
        ) AS link_row(link)
      ),
      '{}'::jsonb
    )
    ELSE 'null'::jsonb
  END;
$function$;
