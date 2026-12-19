-- Fresh 0281 only. Keep the initial owner's real opt-in inside its synthetic
-- membership and permission intervals. Restore all definitions after the seed.
CREATE TEMP TABLE owner_clock_0284 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition FROM pg_proc p WHERE p.oid IN (
  'pg_temp.fixture_0164_seed(text)'::regprocedure,
  'app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure,
  'app_private.configure_management_follow_up_consent_opt_in_v1(uuid,uuid,text,uuid,integer,boolean)'::regprocedure);
DO $clock$
DECLARE seed text; strict_definition text; opt_in text;
BEGIN
  SELECT definition INTO STRICT seed FROM owner_clock_0284 WHERE oid='pg_temp.fixture_0164_seed(text)'::regprocedure;
  SELECT definition INTO STRICT strict_definition FROM owner_clock_0284
    WHERE oid='app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure;
  SELECT definition INTO STRICT opt_in FROM owner_clock_0284
    WHERE oid='app_private.configure_management_follow_up_consent_opt_in_v1(uuid,uuid,text,uuid,integer,boolean)'::regprocedure;
  IF position('VALUES(membership_value,workspace_value,c.app_user_id,transaction_timestamp());' IN seed)=0
    OR position('VALUES(project_membership_value,membership_value,project_value,clock_timestamp());' IN seed)=0
    OR position($a$'release_management_reports',clock_timestamp()$a$ IN seed)=0
    OR position($a$'view_anonymous_analytics',clock_timestamp()$a$ IN seed)=0
    OR position('reference_at_utc = clock_timestamp();' IN strict_definition)=0
    OR position(E'authorization_reference_at_utc :=\n    pg_catalog.clock_timestamp();' IN opt_in)=0
  THEN RAISE EXCEPTION '0284 initial owner clock definition drift'; END IF;
  seed:=replace(seed,'VALUES(membership_value,workspace_value,c.app_user_id,transaction_timestamp());',
    'VALUES(membership_value,workspace_value,c.app_user_id,transaction_timestamp()-interval ''3 hours'');');
  seed:=replace(seed,'VALUES(project_membership_value,membership_value,project_value,clock_timestamp());',
    'VALUES(project_membership_value,membership_value,project_value,transaction_timestamp()-interval ''2 hours'');');
  seed:=replace(seed,$a$'release_management_reports',clock_timestamp()$a$,$a$'release_management_reports',transaction_timestamp()-interval '1 hour'$a$);
  seed:=replace(seed,$a$'view_anonymous_analytics',clock_timestamp()$a$,$a$'view_anonymous_analytics',transaction_timestamp()-interval '1 hour'$a$);
  EXECUTE seed;
  EXECUTE replace(strict_definition,'reference_at_utc = clock_timestamp();',
    'reference_at_utc = transaction_timestamp()-interval ''45 minutes'';');
  EXECUTE replace(opt_in,E'authorization_reference_at_utc :=\n    pg_catalog.clock_timestamp();',
    'authorization_reference_at_utc := transaction_timestamp()-interval ''45 minutes'';');
END $clock$;
