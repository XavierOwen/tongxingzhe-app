-- Current readers/writers still assume the original NOT NULL schema.
SELECT pg_temp.check_replays_0275(false);
SELECT pg_temp.check_other_replays_0276(false);

\ir legacy_publisher_comparisons_0275.sql
DO $replay$
DECLARE r record; original text;
BEGIN
  FOR r IN SELECT 'release_management_'||family||'_week_v2' AS routine,'existing_release.requested_by_app_user_id <> requested_app_user_id' AS anchor,
    'existing_release.requested_by_app_user_id IS DISTINCT FROM requested_app_user_id' AS replacement FROM families_0275
    UNION ALL SELECT 'configure_project_reporting_time_zone_v1','replay_version.requested_by_app_user_id <> requested_app_user_id',
      'replay_version.requested_by_app_user_id IS DISTINCT FROM requested_app_user_id'
    UNION ALL SELECT 'configure_management_follow_up_consent_opt_in_v1','replay_version.requested_by_app_user_id <> trusted_app_user_id',
      'replay_version.requested_by_app_user_id IS DISTINCT FROM trusted_app_user_id' LOOP
    SELECT pg_get_functiondef(oid) INTO STRICT original FROM pg_proc WHERE pronamespace='app_private'::regnamespace AND proname=r.routine;
    IF length(original)-length(replace(original,r.anchor,''))<>length(r.anchor)
    THEN RAISE EXCEPTION '0276 configuration/week replay comparison drift in %',r.routine; END IF;
    EXECUTE replace(original,r.anchor,r.replacement);
  END LOOP;
END
$replay$;
SELECT pg_temp.check_replays_0275(true);
SELECT pg_temp.check_other_replays_0276(true);

-- Time-zone output currently includes the requester. The candidate keeps the
-- complete version/clock context, with the old account field becoming NULL.
-- Opt-in status has no requester in its read contract and stays exactly equal.
DO $config$
DECLARE s record; before_row record; current_doc jsonb; expected_doc jsonb; field text;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR before_row IN TABLE zone_before_0276 LOOP
    SELECT document INTO STRICT current_doc FROM zone_documents_0276 z
      WHERE z.project_id=before_row.project_id AND z.version_number=before_row.version_number;
    expected_doc:=CASE WHEN before_row.document->>'requested_by_app_user_id'=s.actor_id::text
      THEN jsonb_set(before_row.document,'{requested_by_app_user_id}','null'::jsonb) ELSE before_row.document END;
    IF expected_doc IS DISTINCT FROM current_doc THEN RAISE EXCEPTION '0276 a time-zone version changed outside the requester field'; END IF;
  END LOOP;
  FOR before_row IN TABLE zone_states_before_0276 LOOP
    SELECT document INTO STRICT current_doc FROM zone_states_0276 z WHERE z.project_id=before_row.project_id AND z.reference_at=before_row.reference_at;
    expected_doc:=before_row.document;
    FOREACH field IN ARRAY ARRAY['current','pending'] LOOP
      IF before_row.document->field->>'requested_by_app_user_id'=s.actor_id::text
      THEN expected_doc:=jsonb_set(expected_doc,ARRAY[field,'requested_by_app_user_id'],'null'::jsonb); END IF;
    END LOOP;
    IF expected_doc IS DISTINCT FROM current_doc THEN RAISE EXCEPTION '0276 time-zone state/selection changed'; END IF;
  END LOOP;
  IF EXISTS (TABLE opt_in_before_0276 EXCEPT TABLE opt_in_states_0276) OR (SELECT count(*) FROM zone_before_0276)<>4
    OR (SELECT count(*) FROM zone_states_before_0276)<>4 OR (SELECT count(*) FROM opt_in_before_0276)<>2
  THEN RAISE EXCEPTION '0276 changed or incomplete config state'; END IF;
END
$config$;

-- Existing report contents and lifecycle are still available to the
-- continuing authorized reader. Let actual reads append their own events
-- under the same candidate structure, then roll back this control.
SAVEPOINT joint_reads_0276;
CREATE TEMP TABLE before_reads_0276 AS TABLE history_0275;
SELECT pg_temp.check_reads_0275(false);
DO $read_delta$
DECLARE s record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF (SELECT count(*) FROM history_0275 r WHERE NOT EXISTS (SELECT FROM before_reads_0276 b
      WHERE (r.relation_id,r.row_id)=(b.relation_id,b.row_id)))<>64
    OR EXISTS (SELECT FROM history_0275 r WHERE NOT EXISTS (SELECT FROM before_reads_0276 b
        WHERE (r.relation_id,r.row_id)=(b.relation_id,b.row_id))
        AND (r.kind<>'access' OR r.actor_id IS DISTINCT FROM s.owner_id OR r.deleted_author_key IS NOT NULL))
    OR EXISTS (SELECT FROM before_reads_0276 b LEFT JOIN history_0275 r USING(relation_id,row_id) WHERE b.document IS DISTINCT FROM r.document)
  THEN RAISE EXCEPTION '0276 continuing reads changed another identity or missed its audits'; END IF;
END
$read_delta$;
ROLLBACK TO joint_reads_0276;

-- Current opt-in is still enabled after two historical changes by the
-- deleted publisher. A different, currently authorized user can continue
-- each week lineage using the prior report preserved by that publisher.
CREATE TEMP TABLE before_successor_0276 AS TABLE history_0275;
CREATE TEMP TABLE successor_week_0276(family text,project_id uuid,request_id uuid,receipt jsonb);
DO $successor$
DECLARE s record; w record; request uuid; result jsonb; replay jsonb; saved jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR w IN TABLE week_requests_0276 LOOP
    request:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
      INTO STRICT result USING request,s.owner_id,w.project_id;
    IF result->>'result_status' IS DISTINCT FROM 'approved' OR result->>'compared_snapshot_id' IS DISTINCT FROM w.receipt->>'released_snapshot_id'
    THEN RAISE EXCEPTION '0276 % successor lost week lineage: %',w.family,result; END IF;
    INSERT INTO successor_week_0276 VALUES(w.family,w.project_id,request,result);
    saved:=pg_temp.fixture_database_state();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
      INTO STRICT replay USING request,s.owner_id,w.project_id;
    IF replay IS DISTINCT FROM result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0276 new week replay changed state'; END IF;
  END LOOP;
  IF (SELECT count(*) FROM successor_week_0276)<>6
    OR EXISTS (SELECT FROM before_successor_0276 b LEFT JOIN history_0275 r USING(relation_id,row_id) WHERE b.document IS DISTINCT FROM r.document)
  THEN RAISE EXCEPTION '0276 new week releases disturbed joint history'; END IF;
END
$successor$;
