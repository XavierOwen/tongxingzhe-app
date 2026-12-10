-- Compare equal UTC instants across fractional-second spellings without rewriting snapshots.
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
          answer - 'questionId'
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
          link - 'targetId'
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
