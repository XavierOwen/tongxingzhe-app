-- A forward change that crosses midnight can reach the nominal weekday
-- before its gap-adjusted boundary. Keep the preceding cycle until it arrives.
DO $midnight_gap$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  current_candidate text := $anchor$    (app_private.personal_action_plan_local_midnight_v1(cycle_date, statistics_time_zone)),$anchor$;
  previous_candidate text := $anchor$    (app_private.personal_action_plan_local_midnight_v1(cycle_date - 7, statistics_time_zone)),$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.personal_action_plan_cycle_start(timestamptz,text,integer)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, current_candidate, ''))
       <> length(current_candidate)
     OR position(previous_candidate IN original.prosrc) <> 0
  THEN
    RAISE EXCEPTION '0175 personal plan cycle-start candidate anchor drift';
  END IF;

  source := replace(original.prosrc, current_candidate, previous_candidate || E'\n' || current_candidate);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0175 personal plan cycle-start metadata drift';
  END IF;
END
$midnight_gap$;
