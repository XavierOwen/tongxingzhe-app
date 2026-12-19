-- Match two identities only if their kind and value both agree. In particular,
-- two absent live accounts cannot establish a common historical publisher.
CREATE FUNCTION pg_temp.publisher_match_sql_0275(attempt_alias text,snapshot_alias text) RETURNS text
LANGUAGE sql AS $match$
SELECT format('((%1$I.requested_by_app_user_id IS NOT NULL AND %1$I.requested_by_app_user_id=%2$I.created_by_app_user_id)
  OR (%1$I.requested_by_app_user_id IS NULL AND %2$I.created_by_app_user_id IS NULL
    AND %1$I.deleted_author_key IS NOT NULL AND %1$I.deleted_author_key=%2$I.deleted_author_key))',$1,$2)
$match$;

DO $typed$
DECLARE routine record; original text; captures text[]; pattern text; changed_count integer:=0;
  ordinary constant text:='(([a-z_]+)\.requested_by_app_user_id[[:space:]]*=[[:space:]]*([a-z_]+)\.created_by_app_user_id)';
  frozen constant text:='(([a-z_]+)\.created_by_app_user_id[[:space:]]+IS NOT DISTINCT FROM[[:space:]]+([a-z_]+)\.requested_by_app_user_id)';
BEGIN
  FOR routine IN SELECT p.oid,p.proname FROM pg_proc p WHERE p.pronamespace='app_private'::regnamespace AND p.proname IN (
    'management_report_snapshot_has_trusted_channel_v2_provenance_v1',
    'current_city_snapshot_replacement_provenance_v1','interest_snapshot_replacement_provenance_v1',
    'original_region_snapshot_replacement_provenance_v1','follow_up_consent_ratio_snapshot_replacement_provenance_v1',
    'validate_management_interest_snapshot_access_insert_v1','read_authorized_management_interest_report_snapshot_v1',
    'list_authorized_management_interest_report_snapshots_v1',
    'validate_management_original_region_snapshot_access_insert_v1','read_authorized_management_original_region_report_snapshot_v1',
    'list_authorized_management_original_region_report_snapshots_v1',
    'validate_management_follow_up_consent_snapshot_access_insert_v1','read_authorized_management_follow_up_consent_report_snapshot_v1',
    'list_authorized_management_follow_up_consent_snapshots_v1',
    'validate_management_current_city_report_document_v1','validate_management_interest_report_document_v1',
    'validate_management_original_region_report_document_v1','validate_management_follow_up_consent_ratio_report_document_v1'
  ) LOOP
    original:=pg_get_functiondef(routine.oid);
    pattern:=CASE WHEN routine.proname LIKE '%document_v1' THEN frozen ELSE ordinary END;
    IF (SELECT count(*) FROM regexp_matches(original,pattern,'g'))<>1
    THEN RAISE EXCEPTION '0275 historical comparison drift in %',routine.proname; END IF;
    captures:=regexp_match(original,pattern);
    EXECUTE replace(original,captures[1],CASE WHEN pattern=frozen
      THEN pg_temp.publisher_match_sql_0275(captures[3],captures[2])
      ELSE pg_temp.publisher_match_sql_0275(captures[2],captures[3]) END);
    changed_count:=changed_count+1;
  END LOOP;
  IF changed_count<>18 THEN RAISE EXCEPTION '0275 historical comparison inventory drift'; END IF;
END
$typed$;

-- Channel and current-city access paths previously relied on the immutable
-- INSERT provenance for the creator. Preserve their predicates and require
-- the same typed match for archived snapshots as well.
DO $access$
DECLARE r record; original text; match_expression text;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('read_authorized_management_report_snapshot_v1','attempt.released_snapshot_id = stored_snapshot.snapshot_id','stored_snapshot'),
    ('validate_management_report_snapshot_access_insert_v1','attempt.released_snapshot_id = NEW.resolved_snapshot_id',NULL),
    ('list_authorized_management_report_snapshots_v1','attempt.released_snapshot_id = snapshot.snapshot_id','snapshot'),
    ('export_authorized_management_report_snapshot_v1','attempt.released_snapshot_id = stored_snapshot.snapshot_id','snapshot'),
    ('validate_management_report_snapshot_export_insert_v1','attempt.released_snapshot_id = NEW.resolved_snapshot_id','snapshot'),
    ('read_authorized_management_current_city_report_snapshot_v1','attempt.released_snapshot_id = stored_snapshot.snapshot_id','stored_snapshot'),
    ('validate_current_city_snapshot_access_insert_v1','attempt.released_snapshot_id = NEW.resolved_snapshot_id','stored_snapshot'),
    ('list_authorized_management_current_city_report_snapshots_v1','attempt.released_snapshot_id = snapshot.snapshot_id','snapshot')
  ) patches(routine,anchor,snapshot_alias) LOOP
    SELECT pg_get_functiondef(p.oid) INTO STRICT original FROM pg_proc p
    WHERE p.pronamespace='app_private'::regnamespace AND p.proname=r.routine;
    IF length(original)-length(replace(original,r.anchor,''))<>length(r.anchor)
    THEN RAISE EXCEPTION '0275 access comparison drift in %',r.routine; END IF;
    IF r.snapshot_alias IS NULL THEN
      match_expression:='EXISTS (SELECT 1 FROM app_private.management_report_snapshots proof_snapshot
        WHERE proof_snapshot.snapshot_id=NEW.resolved_snapshot_id AND '
        ||pg_temp.publisher_match_sql_0275('attempt','proof_snapshot')||')';
    ELSE
      match_expression:=pg_temp.publisher_match_sql_0275('attempt',r.snapshot_alias);
    END IF;
    EXECUTE replace(original,r.anchor,r.anchor||' AND '||match_expression);
  END LOOP;
END
$access$;

-- These comparisons concern the current caller's ownership of an old request,
-- so an absent live account must always conflict with a non-null caller.
DO $replay$
DECLARE r record; original text; pattern text; captures text[];
BEGIN
  FOR r IN SELECT release_function AS routine,'existing_attempt' AS variable FROM families_0275
    UNION ALL SELECT replacement_function,'existing_replacement' FROM families_0275
    UNION ALL SELECT 'release_management_report_snapshot_v1','existing_attempt' LOOP
    SELECT pg_get_functiondef(p.oid) INTO STRICT original FROM pg_proc p WHERE p.pronamespace='app_private'::regnamespace AND p.proname=r.routine;
    pattern:='('||r.variable||'\.requested_by_app_user_id[[:space:]]*<>[[:space:]]*requested_app_user_id)';
    IF (SELECT count(*) FROM regexp_matches(original,pattern,'g'))<>1 THEN RAISE EXCEPTION '0275 replay anchor drift %',r.routine; END IF;
    captures:=regexp_match(original,pattern);
    EXECUTE replace(original,captures[1],r.variable||'.requested_by_app_user_id IS DISTINCT FROM requested_app_user_id');
  END LOOP;
END
$replay$;
