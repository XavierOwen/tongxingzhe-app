-- Current readers and request functions still carry the original NOT NULL
-- assumptions. Exercise them before changing any comparison.
SELECT pg_temp.check_replays_0275(false);
SAVEPOINT naive_reads_0275;
SELECT pg_temp.check_reads_0275(true);
ROLLBACK TO naive_reads_0275;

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

SELECT pg_temp.check_replays_0275(true);
SAVEPOINT corrected_reads_0275;
SELECT pg_temp.check_reads_0275(false);
ROLLBACK TO corrected_reads_0275;

-- A wrong archived snapshot key must not turn two NULL identities into
-- trusted provenance. Test actual detail, directory and lifecycle responses
-- and keep their synthetic failure audits out of the valid baseline.
DO $wrong_key$
DECLARE s record; r record; bad_key uuid; result jsonb; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT DISTINCT deleted_author_key INTO STRICT bad_key FROM history_0275 WHERE workspace_id=s.other_org_id AND deleted_author_key IS NOT NULL;
  FOR r IN SELECT q.*,f.read_function,f.directory_function,f.replacement_function,f.reason,l.reader AS lifecycle_function
    FROM releases_0275 q JOIN families_0275 f USING(family) JOIN lifecycle_names_0275 l USING(family)
    WHERE q.project_id=s.project_id AND q.ordinal=3 LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      UPDATE app_private.management_report_snapshots SET deleted_author_key=bad_key WHERE snapshot_id=r.snapshot_id;
      SET LOCAL session_replication_role=origin;
      EXECUTE format('SELECT app_private.%I($1,$2,$3)',r.read_function) INTO STRICT result USING s.owner_id,r.project_id,r.snapshot_id;
      IF result->>'result_status' IS DISTINCT FROM 'untrusted_provenance' OR result->>'protected_report' IS NOT NULL
      THEN RAISE EXCEPTION '0275 % trusted a mismatched historical key',r.family; END IF;
      EXECUTE format('SELECT app_private.%I($1,$2)',r.directory_function) INTO STRICT result USING s.owner_id,r.project_id;
      IF EXISTS (SELECT FROM jsonb_array_elements(result->'snapshots') snapshot WHERE snapshot->>'snapshot_id'=r.snapshot_id::text)
      THEN RAISE EXCEPTION '0275 % directory leaked mismatched provenance',r.family; END IF;
      EXECUTE format('SELECT app_private.%I($1,$2)',r.lifecycle_function) INTO STRICT result USING r.project_id,r.snapshot_id;
      IF result->>'lifecycle_status' IS DISTINCT FROM 'not_found'
      THEN RAISE EXCEPTION '0275 % lifecycle trusted mismatched provenance',r.family; END IF;
      IF r.family='channel' THEN
        result:=app_private.export_authorized_management_report_snapshot_v1(s.owner_id,r.project_id,r.snapshot_id);
        IF result->>'result_status' IS DISTINCT FROM 'untrusted_provenance' OR result->>'export_document' IS NOT NULL
        THEN RAISE EXCEPTION '0275 channel export trusted a mismatched historical key'; END IF;
      END IF;
      BEGIN
        EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,$5,$6)',r.replacement_function)
          USING gen_random_uuid(),s.owner_id,r.project_id,r.snapshot_id,
          (SELECT snapshot_id FROM releases_0275 WHERE project_id=r.project_id AND family=r.family AND ordinal=4),r.reason;
        RAISE EXCEPTION '0275 % replacement accepted mismatched snapshot',r.family;
      EXCEPTION WHEN invalid_parameter_value THEN
        IF SQLERRM NOT LIKE '%replacement provenance is untrusted' THEN RAISE; END IF;
      END;
      RAISE EXCEPTION USING ERRCODE='P0275',MESSAGE='0275 rollback wrong key control';
    EXCEPTION WHEN SQLSTATE 'P0275' THEN
      IF SQLERRM<>'0275 rollback wrong key control' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0275 wrong key control changed state'; END IF;
  END LOOP;
END
$wrong_key$;

CREATE TEMP TABLE archived_before_successor_0275 AS TABLE history_0275;
CREATE TEMP TABLE successor_requests_0275(family text,project_id uuid,request_id uuid,receipt jsonb);
CREATE TEMP TABLE successor_replacements_0275(family text,request_id uuid,receipt jsonb);
DO $successor$
DECLARE s record; f record; p uuid; prior uuid; old_id uuid; new_id uuid; req uuid; result jsonb; replay jsonb; saved jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR f IN TABLE families_0275 LOOP
    FOR p IN SELECT s.project_id UNION ALL SELECT s.other_project_id WHERE f.family='channel' LOOP
      SELECT snapshot_id INTO STRICT prior FROM releases_0275 WHERE project_id=p AND family=f.family
        AND ordinal=(CASE WHEN p=s.project_id THEN 5 ELSE 3 END);
      req:=gen_random_uuid();
      EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',f.release_function)
        INTO STRICT result USING req,s.owner_id,p,f.report_id;
      IF result->>'result_status' IS DISTINCT FROM 'approved' OR result->>'compared_snapshot_id' IS DISTINCT FROM prior::text
      THEN RAISE EXCEPTION '0275 % future release did not compare against archived publisher: %',f.family,result; END IF;
      INSERT INTO successor_requests_0275 VALUES(f.family,p,req,result);
      saved:=pg_temp.fixture_database_state();
      EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',f.release_function)
        INTO STRICT replay USING req,s.owner_id,p,f.report_id;
      IF replay IS DISTINCT FROM result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
      THEN RAISE EXCEPTION '0275 new release replay changed history'; END IF;
    END LOOP;

    SELECT snapshot_id INTO STRICT old_id FROM releases_0275 WHERE project_id=s.project_id AND family=f.family AND ordinal=3;
    SELECT snapshot_id INTO STRICT new_id FROM releases_0275 WHERE project_id=s.project_id AND family=f.family AND ordinal=4;
    req:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,$5,$6)',f.replacement_function)
      INTO STRICT result USING req,s.owner_id,s.project_id,old_id,new_id,f.reason;
    IF result->>'result_status' IS DISTINCT FROM 'completed' THEN RAISE EXCEPTION '0275 % successor replacement failed: %',f.family,result; END IF;
    INSERT INTO successor_replacements_0275 VALUES(f.family,req,result);
    saved:=pg_temp.fixture_database_state();
    EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,$5,$6)',f.replacement_function)
      INTO STRICT replay USING req,s.owner_id,s.project_id,old_id,new_id,f.reason;
    IF replay IS DISTINCT FROM result OR saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0275 new replacement replay changed history'; END IF;
  END LOOP;
  IF (SELECT count(*) FROM successor_requests_0275)<>6 OR (SELECT count(*) FROM successor_replacements_0275)<>5
    OR EXISTS (SELECT FROM archived_before_successor_0275 b LEFT JOIN history_0275 h USING(relation_id,row_id) WHERE b.document IS DISTINCT FROM h.document)
    OR EXISTS (SELECT FROM snapshots_with_source_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM delegated_with_source_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM replacement_sources_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_pair IS NOT TRUE)
  THEN RAISE EXCEPTION '0275 successor disturbed archived history'; END IF;
END
$successor$;
