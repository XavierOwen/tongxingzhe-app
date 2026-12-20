CREATE FUNCTION pg_temp.replay_0292(requested_label text) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE s record; m record; t record; result jsonb; replay timestamptz;
BEGIN
  SELECT * INTO STRICT s FROM scope_0283 WHERE label=requested_label;
  SELECT * INTO STRICT m FROM merge_0283 WHERE label=requested_label;
  SELECT * INTO STRICT t FROM terminal_0292 WHERE label=requested_label;
  replay:=app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,
    m.mixed_request_id,m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,m.resolution_fingerprint,
    m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack);
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(s.app_user_id,s.workspace_id,s.project_id,t.dispatch_request_id) d;
  IF replay IS DISTINCT FROM m.confirmed_at OR result IS DISTINCT FROM t.results
  THEN RAISE EXCEPTION '0292 exact mixed or retention replay changed result for %',requested_label; END IF;
END
$replay$;

DO $native$
DECLARE c record; m record; t record; head record; ended record; old_row jsonb; new_row jsonb;
  actual_history jsonb; expected_revisions jsonb; actual_catalog jsonb; saved jsonb:=pg_temp.fixture_database_state();
  versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  IF (SELECT count(*) FROM merge_0283)<>2 OR (SELECT count(*) FROM terminal_0292)<>2
    OR (SELECT count(*) FROM pending_0283)<>4 OR (SELECT count(*) FROM terminal_pending_0292)<>4
    OR (SELECT count(DISTINCT mixed_request_id) FROM merge_0283)<>1
    OR (SELECT count(DISTINCT dispatch_request_id) FROM terminal_0292)<>1
    OR (SELECT count(*) FROM terminal_0292 t JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 a USING(generation_id) WHERE g.valid_source AND a.valid_source)<>2
    OR (SELECT count(*) FROM merge_0283 m JOIN activation_proofs_0280 a USING(generation_id) WHERE a.valid_source)<>2
    OR (SELECT count(*) FROM terminal_pending_0292 p JOIN terminal_pending_0280 q USING(pending_fact_id)
      WHERE q.valid_source AND q.kind=p.kind AND q.generation_id=p.generation_id)<>4
    OR (SELECT count(*) FROM end_manifest_0292 captured JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
      WHERE (captured.fact_count,captured.fact_fingerprint,captured.ended_at)=(e.fact_count,e.fact_fingerprint,e.ended_at_utc) AND captured.fact_count=5)<>2
    OR EXISTS (SELECT FROM terminal_0292 t JOIN generation_proofs_0280 g USING(generation_id)
      JOIN end_manifest_0292 e USING(generation_id) WHERE e.fact_fingerprint IS NOT DISTINCT FROM g.current_fact_fingerprint)
    OR (SELECT count(*) FROM merge_0283 m JOIN confirmed_generations_0283 g USING(generation_id)
      WHERE g.valid_source IS NOT TRUE)<>2
    OR EXISTS (SELECT FROM children_0283 h WHERE ((saved->CASE h.kind
      WHEN 'mixed' THEN 'app_private.personal_merge_mixed_resolution_requests_v1'
      WHEN 'entry' THEN 'app_private.personal_merge_mixed_project_entry_requests_v1'
      WHEN 'origin' THEN 'app_private.personal_merge_mixed_project_entry_origins_v1'
      ELSE h.kind END) @> jsonb_build_array(h.document)) IS NOT TRUE)
  THEN RAISE EXCEPTION '0292 genuine later retention receipt, pending facts or original mixed children differ'; END IF;

  FOR c IN TABLE scope_0283 LOOP
    SELECT * INTO STRICT m FROM merge_0283 WHERE label=c.label;
    SELECT * INTO STRICT t FROM terminal_0292 WHERE label=c.label;
    SELECT * INTO STRICT ended FROM end_manifest_0292 WHERE generation_id=t.generation_id;
    SELECT * INTO STRICT head FROM app_data.promotion_target_project_relationships
    WHERE promotion_target_id=t.shared_target AND project_id=c.project_id;
    IF t.shared_target<>m.second_target OR t.third_target=m.first_target
      OR (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 r WHERE r.promotion_target_id=t.shared_target)<>2
      OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 r WHERE r.generation_id IN (m.generation_id,t.generation_id))
      OR NOT EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 g
        WHERE g.generation_id=t.generation_id AND g.activated_at_utc>=m.confirmed_at)
      OR (SELECT count(*) FROM app_data.promotion_target_retention_events e
        WHERE e.workspace_id=c.workspace_id AND e.actor_app_user_id=c.app_user_id AND e.event_type='anonymized'
          AND e.reason='retention_expired' AND e.promotion_target_id IN (t.shared_target,t.third_target)
          AND e.occurred_at=ended.ended_at)<>2
      OR NOT EXISTS (SELECT FROM app_data.promotion_targets p WHERE p.promotion_target_id=m.first_target AND p.status='active')
      OR NOT EXISTS (SELECT FROM app_data.contact_target_links l WHERE l.contact_id=t.known_contact_id
        AND l.promotion_target_id=t.shared_target AND l.merge_generation_id=t.generation_id)
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,t.dispatch_request_id) IS NOT TRUE
      OR t.proof_after_activation IS NOT TRUE OR t.proof_before_dispatch IS NOT TRUE
      OR app_private.personal_merge_mixed_project_entry_resolution_proof_v1(c.app_user_id,m.mixed_request_id) IS NOT FALSE
      OR t.original_catalog IS DISTINCT FROM t.catalog_before_dispatch
      OR jsonb_array_length(t.original_catalog)<>10
      OR head.current_revision<>(t.head_before->>'current_revision')::integer+1
      OR head.current_lifecycle_status<>'ended' OR head.current_follow_up_note IS NOT NULL
      OR head.merge_generation_id<>m.generation_id
      OR NOT EXISTS (SELECT FROM app_data.promotion_target_relationship_revisions v
        WHERE (v.promotion_target_id,v.project_id,v.revision_number)=(head.promotion_target_id,head.project_id,head.current_revision)
          AND v.merge_generation_id IS NULL AND v.reason_code='target_request' AND v.new_lifecycle_status='ended'
          AND v.changed_at=ended.ended_at)
    THEN RAISE EXCEPTION '0292 actual overlap, anonymization or old native proof differs for %',c.label; END IF;

    -- Only the original relationship head metadata changes in its first
    -- known-source catalog. None of the original contact or revision keys move.
    actual_catalog:=pg_temp.catalog_0290(m.generation_id);
    SELECT x INTO STRICT old_row FROM jsonb_array_elements(t.original_catalog) x
    EXCEPT SELECT x FROM jsonb_array_elements(actual_catalog) x;
    SELECT x INTO STRICT new_row FROM jsonb_array_elements(actual_catalog) x
    EXCEPT SELECT x FROM jsonb_array_elements(t.original_catalog) x;
    IF (old_row->>0,old_row->>1,old_row->>2,old_row->>3) IS DISTINCT FROM
        ('project_relationship',t.shared_target::text,c.project_id::text,t.head_before->>'current_revision')
      OR (new_row->>0,new_row->>1,new_row->>2,new_row->>3) IS DISTINCT FROM
        ('project_relationship',t.shared_target::text,c.project_id::text,head.current_revision::text)
      OR old_row->>4=new_row->>4 OR jsonb_array_length(actual_catalog)<>10
    THEN RAISE EXCEPTION '0292 first catalog differs beyond its anonymized relationship head'; END IF;

    -- Retention deliberately rewrites sensitive fields of the shared object's
    -- old relationship revisions. Check every other captured field and child.
    actual_history:=pg_temp.immutable_mixed_0290(m.generation_id);
    SELECT jsonb_agg(CASE WHEN (doc->>'promotion_target_id')::uuid=t.shared_target THEN
      doc||jsonb_build_object('follow_up_note',NULL::text,'reason_detail',NULL::text,'requested_follow_up_note',NULL::text)
      ELSE doc END ORDER BY ordinal) INTO expected_revisions
    FROM jsonb_array_elements(t.original_history->'revisions') WITH ORDINALITY x(doc,ordinal);
    IF expected_revisions IS DISTINCT FROM actual_history->'revisions'
      OR t.original_history-'revisions' IS DISTINCT FROM actual_history-'revisions'
      OR t.original_history->'revisions' IS NOT DISTINCT FROM actual_history->'revisions'
    THEN RAISE EXCEPTION '0292 original receipt or non-sensitive history changed'; END IF;

    PERFORM pg_temp.replay_0292(c.label);
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0292 historical replays wrote to original or independent facts'; END IF;
END
$native$;
