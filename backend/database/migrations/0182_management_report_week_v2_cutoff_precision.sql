-- The pair assessor compares the cutoff carried by the report document.
DO $report_cutoff$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  old_cutoff text := $anchor$to_char(requested_data_cutoff_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')$anchor$;
  exact_cutoff text := $cutoff$regexp_replace(to_char(
      requested_data_cutoff_utc AT TIME ZONE 'UTC',
      'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
    ), '000Z$', 'Z')$cutoff$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_private.resolve_management_report_periods_v2(text,timestamptz)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, old_cutoff, '')) <> length(old_cutoff) THEN
    RAISE EXCEPTION '0182 management report cutoff formatter drift';
  END IF;

  source := replace(original.prosrc, old_cutoff, exact_cutoff);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0182 management report cutoff resolver metadata drift';
  END IF;
END
$report_cutoff$;
