CREATE FUNCTION pg_temp.check_replays_0275(expect_conflict boolean) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE s record; r record; result jsonb; saved jsonb:=pg_temp.fixture_database_state(); checked int:=0;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR r IN SELECT q.*,f.release_function,f.report_id FROM releases_0275 q JOIN families_0275 f USING(family) LOOP
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',r.release_function)
      INTO STRICT result USING r.request_id,s.owner_id,r.project_id,r.report_id;
      IF (r.actor_id<>s.owner_id AND expect_conflict) OR result IS DISTINCT FROM r.receipt
      THEN RAISE EXCEPTION '0275 unexpected % release replay for request %',r.family,r.request_id; END IF;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF r.actor_id=s.owner_id OR NOT expect_conflict OR SQLERRM NOT LIKE '%idempotency conflict' THEN RAISE; END IF;
    END;
    IF r.actor_id=s.actor_id THEN
      BEGIN
        EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',r.release_function) USING r.request_id,s.actor_id,r.project_id,r.report_id;
        RAISE EXCEPTION '0275 authorized expired release request';
      EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF; END;
    END IF;
    checked:=checked+1;
  END LOOP;
  FOR r IN SELECT q.*,f.replacement_function FROM replacements_0275 q JOIN families_0275 f USING(family) LOOP
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,$5,$6)',r.replacement_function)
      INTO STRICT result USING r.request_id,s.owner_id,r.project_id,r.superseded_id,r.replacement_id,r.reason;
      IF (r.actor_id<>s.owner_id AND expect_conflict) OR result IS DISTINCT FROM r.receipt
      THEN RAISE EXCEPTION '0275 unexpected % replacement replay for request %',r.family,r.request_id; END IF;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF r.actor_id=s.owner_id OR NOT expect_conflict OR SQLERRM NOT LIKE '%idempotency conflict' THEN RAISE; END IF;
    END;
    IF r.actor_id=s.actor_id THEN
      BEGIN
        EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,$5,$6)',r.replacement_function)
          USING r.request_id,s.actor_id,r.project_id,r.superseded_id,r.replacement_id,r.reason;
        RAISE EXCEPTION '0275 authorized expired replacement request';
      EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF; END;
    END IF;
    checked:=checked+1;
  END LOOP;
  FOR r IN SELECT h.* FROM history_before_0275 h JOIN releases_0275 q
    ON q.request_id=h.row_id AND q.family='channel' WHERE h.kind='delegated' LOOP
    BEGIN
      result:=app_private.release_management_report_snapshot_v1(r.row_id,s.owner_id,r.project_id,
        r.document->>'report_id',(r.document->>'report_version')::integer,r.document->>'reporting_time_zone',
        (r.document->>'data_cutoff_utc')::timestamptz,(r.document->>'requested_at_utc')::timestamptz);
      IF (r.actor_id<>s.owner_id AND expect_conflict) OR result IS DISTINCT FROM r.document->'result_document'
      THEN RAISE EXCEPTION '0275 unexpected delegated release replay'; END IF;
    EXCEPTION WHEN invalid_parameter_value THEN
      IF r.actor_id=s.owner_id OR NOT expect_conflict OR SQLERRM NOT LIKE '%idempotency conflict' THEN RAISE; END IF;
    END;
    checked:=checked+1;
  END LOOP;
  IF checked<>47 OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0275 replay changed data or skipped history'; END IF;
END
$replay$;

CREATE TEMP TABLE lifecycle_names_0275 AS SELECT * FROM (VALUES
  ('channel','read_management_report_snapshot_lifecycle_v1'),
  ('current_city','read_management_current_city_report_snapshot_lifecycle_v1'),
  ('interest','read_management_interest_report_snapshot_lifecycle_v1'),
  ('original_region','read_management_original_region_report_snapshot_lifecycle_v1'),
  ('consent','read_management_follow_up_consent_snapshot_lifecycle_v1')
) names(family,reader);

CREATE FUNCTION pg_temp.check_reads_0275(naive_archival boolean) RETURNS void LANGUAGE plpgsql AS $read$
DECLARE s record; r record; result jsonb; expected_status text; expected_next uuid; missing_detail boolean;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR r IN SELECT q.*,f.read_function,f.directory_function,l.reader AS lifecycle_function
    FROM releases_0275 q JOIN families_0275 f USING(family) JOIN lifecycle_names_0275 l USING(family) LOOP
    missing_detail:=naive_archival AND r.actor_id=s.actor_id AND r.family IN ('interest','original_region','consent');
    EXECUTE format('SELECT app_private.%I($1,$2,$3)',r.read_function) INTO STRICT result USING s.owner_id,r.project_id,r.snapshot_id;
    IF missing_detail THEN
      IF result->>'result_status' IS DISTINCT FROM 'untrusted_provenance' OR result->>'protected_report' IS NOT NULL
      THEN RAISE EXCEPTION '0275 unexpected naive % detail result %',r.family,result; END IF;
    ELSIF result->>'result_status' IS DISTINCT FROM 'completed' OR result->'protected_report' IS DISTINCT FROM r.document
    THEN RAISE EXCEPTION '0275 % report detail changed %',r.family,result; END IF;
    EXECUTE format('SELECT app_private.%I($1,$2)',r.directory_function) INTO STRICT result USING s.owner_id,r.project_id;
    IF (EXISTS (SELECT FROM jsonb_array_elements(result->'snapshots') snapshot WHERE snapshot->>'snapshot_id'=r.snapshot_id::text))=missing_detail
    THEN RAISE EXCEPTION '0275 unexpected % directory membership',r.family; END IF;
    IF r.family='channel' THEN
      result:=app_private.export_authorized_management_report_snapshot_v1(s.owner_id,r.project_id,r.snapshot_id);
      IF result->>'result_status' IS DISTINCT FROM 'completed' OR result#>'{export_document,report}' IS DISTINCT FROM r.document
      THEN RAISE EXCEPTION '0275 channel export changed'; END IF;
    END IF;
    SELECT replacement_id INTO expected_next FROM replacements_0275 WHERE superseded_id=r.snapshot_id;
    expected_status:=CASE WHEN naive_archival AND r.actor_id=s.actor_id THEN 'not_found'
      WHEN expected_next IS NOT NULL THEN 'superseded' ELSE 'active' END;
    IF expected_status='not_found' THEN expected_next:=NULL; END IF;
    EXECUTE format('SELECT app_private.%I($1,$2)',r.lifecycle_function) INTO STRICT result USING r.project_id,r.snapshot_id;
    IF result->>'lifecycle_status' IS DISTINCT FROM expected_status OR result->>'replacement_snapshot_id' IS DISTINCT FROM expected_next::text
    THEN RAISE EXCEPTION '0275 % lifecycle changed %, expected % / %',r.family,result,expected_status,expected_next; END IF;
  END LOOP;
END
$read$;
