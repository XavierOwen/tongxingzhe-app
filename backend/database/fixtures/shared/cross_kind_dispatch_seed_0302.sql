CREATE TEMP TABLE cross_kind_0302(
  skipped_target uuid,partner_target uuid,generation_id uuid,preview_id uuid,activation_request_id uuid,
  dispatch_request_id uuid,contact_id text,former_target_due_at timestamptz);

DO $later$
DECLARE a record; original record; original_unit record; failed uuid; skipped uuid; skipped_phone text;
  partner uuid; preview uuid; generation uuid; ending_child uuid; activation uuid:=gen_random_uuid();
  retry_id uuid:=gen_random_uuid(); later_id uuid:=gen_random_uuid(); result jsonb; manifest record; ended record;
  contact text; contact_result text; formerly_due_at timestamptz; saved jsonb; versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
  SELECT * INTO STRICT original_unit FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,outcome)=(a.app_user_id,original.request_id,'skipped');
  skipped:=original_unit.promotion_target_id;
  SELECT generation_id INTO STRICT failed FROM merges_0280 WHERE label='due' AND kind='institution';
  SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(failed);
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,retry_id) d;
  IF jsonb_array_length(result) IS DISTINCT FROM 1 OR NOT result @> jsonb_build_array(
      jsonb_build_object('unit_kind','generation','unit_id',failed,'outcome','expired'))
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,retry_id) IS NOT TRUE
  THEN RAISE EXCEPTION '0302 actual new request did not retry just the original failed generation: %',result; END IF;
  SELECT * INTO STRICT ended FROM app_private.personal_target_merge_end_events_v1 WHERE generation_id=failed;
  IF (ended.fact_count,ended.fact_fingerprint) IS DISTINCT FROM (manifest.fact_count,manifest.fact_fingerprint)
  THEN RAISE EXCEPTION '0302 generation retry lost the original known-source manifest'; END IF;
  INSERT INTO end_manifest_0280 VALUES(failed,ended.fact_count,ended.fact_fingerprint,ended.ended_at_utc);
  INSERT INTO dispatch_evidence_0300
  SELECT a.label,'generation-retry',retry_id,result,x.parent_row,x.units FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,retry_id) x;

  SELECT phone INTO STRICT skipped_phone FROM app_data.promotion_targets WHERE promotion_target_id=skipped
    AND workspace_id=a.workspace_id AND created_by_app_user_id=a.app_user_id AND status='active';
  IF skipped_phone IS NULL OR original_unit.failure_code<>'not_due'
    OR (app_data.promotion_target_review_due_at(skipped)>clock_timestamp()) IS NOT TRUE
  THEN RAISE EXCEPTION '0302 old skipped root must be an active not-due target with its real matching input'; END IF;
  SELECT (target->>'target_id')::uuid INTO STRICT partner FROM app_data.create_promotion_target(
    a.app_user_id,a.workspace_id,a.project_id,'person','0302 real partner',skipped_phone,NULL,'0302-partner');
  SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
    'https://synthetic-0280.example.test',a.subject,a.project_id,skipped,partner);
  generation:=app_private.activate_personal_target_merge_generation_v2(a.app_user_id,a.project_id,
    activation,preview,skipped,skipped,partner,skipped);
  IF (SELECT count(*) FROM app_private.personal_target_merge_active_members_v1 m
      WHERE m.generation_id=generation AND m.promotion_target_id IN (skipped,partner))<>2
  THEN RAISE EXCEPTION '0302 real activation did not bind the two retained targets'; END IF;

  -- The old skipped dispatch stays replayable even while the ordinary root
  -- is now an active member of a new generation.
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,original.request_id) d;
  IF result IS DISTINCT FROM original.result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0302 original ordinary skip replay changed at reactivation'; END IF;

  contact:='0302-'||a.app_user_id||'-known';
  SELECT result_code INTO STRICT contact_result FROM app_data.apply_contact_submit_v3(a.app_user_id,contact||'-submit',1,
    'contact.submit.v1','0302-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',a.workspace_id,
    'projectId',a.project_id,'questionnaireVersionId',a.questionnaire_version_id,'reason','0302 known retained root',
    'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
    'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,
    'targetLinks',jsonb_build_array(jsonb_build_object('targetId',skipped,'targetType','person','responseLevel',1,
      'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true))));
  IF contact_result<>'accepted' THEN RAISE EXCEPTION '0302 new known contact rejected: %',contact_result; END IF;
  PERFORM app_data.update_promotion_target_relationship(a.app_user_id,a.workspace_id,a.project_id,skipped,
    1,1,'active','0302 known project','progress_update',NULL,'0302-known-project',NULL);
  SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(generation);

  -- Age only the later partner. The original skipped object is still not
  -- due on its own; the native pair deadline uses their earlier due time.
  formerly_due_at:=app_data.promotion_target_review_due_at(skipped);
  UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months' WHERE promotion_target_id=partner;
  IF formerly_due_at<=clock_timestamp() OR (app_data.promotion_target_review_due_at(partner)<=clock_timestamp()) IS NOT TRUE
  THEN RAISE EXCEPTION '0302 expected only the new endpoint to be due'; END IF;
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,later_id) d;
  IF jsonb_array_length(result) IS DISTINCT FROM 1 OR NOT result @> jsonb_build_array(
      jsonb_build_object('unit_kind','generation','unit_id',generation,'outcome','expired'))
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,later_id) IS NOT TRUE
  THEN RAISE EXCEPTION '0302 original ordinary root did not expire under its real new generation: %',result; END IF;
  SELECT child_request_id INTO STRICT ending_child FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,generation_id)=(a.app_user_id,later_id,generation);
  SELECT * INTO STRICT ended FROM app_private.personal_target_merge_end_events_v1 WHERE generation_id=generation;
  IF (ended.fact_count,ended.fact_fingerprint) IS DISTINCT FROM (manifest.fact_count,manifest.fact_fingerprint)
    OR ended.fact_count<=0 OR ended.request_id<>ending_child OR ended.ended_at_utc>=formerly_due_at
  THEN RAISE EXCEPTION '0302 latest generation ending does not match actual selection and manifest'; END IF;

  INSERT INTO cross_kind_0302 VALUES(skipped,partner,generation,preview,activation,later_id,contact,formerly_due_at);
  INSERT INTO merges_0280 VALUES('due','person-reused',skipped,partner,preview,activation,generation,skipped,skipped,partner,skipped);
  INSERT INTO targets_0280 VALUES('due',partner,'person');
  INSERT INTO contacts_0280 VALUES('due',contact,'cross-kind-known');
  INSERT INTO end_manifest_0280 VALUES(generation,ended.fact_count,ended.fact_fingerprint,ended.ended_at_utc);
  INSERT INTO dispatch_evidence_0300
  SELECT a.label,'cross-kind',later_id,result,x.parent_row,x.units FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,later_id) x;
END
$later$;
