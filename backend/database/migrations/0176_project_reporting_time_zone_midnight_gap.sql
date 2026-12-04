-- A forward jump can reach Monday before the old zone's adjusted boundary.
DO $reporting_time_zone_gap$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  legacy_source text := $legacy$
BEGIN
  RETURN (
    (
      date_trunc(
        'week',
        requested_at_utc AT TIME ZONE current_reporting_time_zone
      ) + interval '7 days'
    ) AT TIME ZONE current_reporting_time_zone
  );
END
$legacy$;
  source text := $source$
DECLARE
  nominal_monday timestamp := date_trunc('week', requested_at_utc AT TIME ZONE current_reporting_time_zone);
  adjusted_boundary timestamptz := nominal_monday AT TIME ZONE current_reporting_time_zone;
BEGIN
  IF adjusted_boundary > requested_at_utc
    AND (adjusted_boundary AT TIME ZONE current_reporting_time_zone) > nominal_monday
  THEN
    RETURN adjusted_boundary;
  END IF;
  RETURN (nominal_monday + interval '7 days') AT TIME ZONE current_reporting_time_zone;
END
$source$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_private.project_reporting_time_zone_change_boundary_v1(timestamptz,text)'::regprocedure;

  IF original.prosrc <> legacy_source THEN
    RAISE EXCEPTION '0176 project reporting time zone boundary implementation drift';
  END IF;

  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0176 project reporting time zone boundary metadata drift';
  END IF;
END
$reporting_time_zone_gap$;
