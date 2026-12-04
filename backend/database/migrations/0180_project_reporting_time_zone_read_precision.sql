-- Keep the read timestamps consistent with the microsecond-effective version selection.
DO $reporting_time_zone_precision$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  legacy_document text := $legacy$
  RETURN jsonb_build_object(
    'state_contract_id', 'project_reporting_time_zone_state_v1',
    'project_id', requested_project_id,
    'reference_at_utc', to_char(
      reference_at_utc AT TIME ZONE 'UTC',
      'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'
    ),
    'current', app_private.project_reporting_time_zone_version_document_v1(
      requested_project_id,
      current_version_number
    ),
    'pending', app_private.project_reporting_time_zone_version_document_v1(
      requested_project_id,
      pending_version_number
    )
  );$legacy$;
  precise_document text := $precise$
  RETURN (
    WITH version_documents AS (
      SELECT jsonb_object_agg(
        version_row.version_number,
        app_private.project_reporting_time_zone_version_document_v1(
          requested_project_id, version_row.version_number
        ) || jsonb_build_object(
          'effective_from_utc', regexp_replace(to_char(
            version_row.effective_from_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
          ), '000Z$', 'Z'),
          'requested_at_utc', regexp_replace(to_char(
            version_row.requested_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
          ), '000Z$', 'Z')
        )
      ) AS documents
      FROM app_private.project_reporting_time_zone_versions AS version_row
      WHERE version_row.project_id = requested_project_id
        AND version_row.version_number IN (current_version_number, pending_version_number)
    )
    SELECT jsonb_build_object(
      'state_contract_id', 'project_reporting_time_zone_state_v1',
      'project_id', requested_project_id,
      'reference_at_utc', regexp_replace(to_char(
        reference_at_utc AT TIME ZONE 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
      ), '000Z$', 'Z'),
      'current', documents->current_version_number::text,
      'pending', documents->pending_version_number::text
    )
    FROM version_documents
  );$precise$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_private.read_project_reporting_time_zone_v1(uuid,timestamptz)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, legacy_document, '')) <> length(legacy_document) THEN
    RAISE EXCEPTION '0180 reporting time zone state document drift';
  END IF;

  source := replace(original.prosrc, legacy_document, precise_document);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0180 reporting time zone state function metadata drift';
  END IF;
END
$reporting_time_zone_precision$;
