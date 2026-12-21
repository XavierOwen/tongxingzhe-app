CREATE FUNCTION pg_temp.replay_0295(requested_label text) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE s record; x record; d record; m record; t record; result record; dispatch_result jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0295 WHERE label=requested_label;
  SELECT * INTO STRICT x FROM csv_0295 WHERE label=requested_label;
  SELECT * INTO STRICT d FROM direct_0295 WHERE label=requested_label;
  SELECT * INTO STRICT m FROM merge_0283 WHERE label=requested_label;
  SELECT * INTO STRICT t FROM terminal_0295 WHERE label=requested_label;
  SELECT * INTO STRICT result FROM app_data.confirm_personal_target_csv_import_v1(s.issuer,s.subject,s.project_id,x.preview_id,
    x.request_id,x.requested_rows,x.actions);
  IF result.outcome<>'confirmed' OR result.created_count<>2 OR result.created_targets IS DISTINCT FROM x.created_targets
    OR app_private.activate_personal_target_merge_generation_v2(s.app_user_id,s.project_id,d.activation_request_id,
      d.preview_id,d.first_target,d.first_target,d.second_target,d.first_target) IS DISTINCT FROM d.generation_id
    OR app_private.confirm_personal_merge_contact_resolutions_v1(s.app_user_id,s.workspace_id,s.project_id,d.split_request_id,
      d.generation_id,d.known_fingerprint,d.pending_fingerprint,d.resolution_fingerprint,d.assignments,d.choices) IS DISTINCT FROM d.ended_at
    OR app_private.activate_personal_target_merge_generation_v2(s.app_user_id,s.project_id,m.activation_request_id,
      m.preview_id,m.first_target,m.first_target,m.second_target,m.first_target) IS DISTINCT FROM m.generation_id
    OR app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,m.mixed_request_id,
      m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,m.resolution_fingerprint,
      m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack) IS DISTINCT FROM m.confirmed_at
    OR app_private.activate_personal_target_merge_generation_v2(s.app_user_id,s.project_id,t.activation_request_id,
      t.preview_id,t.first_target,t.first_target,t.second_target,t.first_target) IS DISTINCT FROM t.generation_id
  THEN RAISE EXCEPTION '0295 original CSV, activation or confirmation replay differs for %',requested_label; END IF;
  SELECT jsonb_agg(to_jsonb(q) ORDER BY q.unit_kind,q.unit_id) INTO dispatch_result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(s.app_user_id,s.workspace_id,s.project_id,t.dispatch_request_id) q;
  IF dispatch_result IS DISTINCT FROM t.dispatch_result
  THEN RAISE EXCEPTION '0295 original dispatch replay differs for %',requested_label; END IF;
END
$replay$;

DO $native$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  IF (SELECT count(*) FROM csv_0295)<>2 OR (SELECT count(*) FROM direct_0295)<>2
    OR (SELECT count(*) FROM merge_0283)<>2 OR (SELECT count(*) FROM terminal_0295)<>3
    OR (SELECT count(*) FROM terminal_pending_0295)<>6 OR (SELECT count(*) FROM pending_0283)<>4
    OR (SELECT count(DISTINCT request_id) FROM csv_0295)<>1
    OR (SELECT count(DISTINCT split_request_id) FROM direct_0295)<>1
    OR (SELECT count(DISTINCT mixed_request_id) FROM merge_0283)<>1
    OR (SELECT count(DISTINCT dispatch_request_id) FROM terminal_0295 WHERE dispatch_request_id IS NOT NULL)<>1
    OR (SELECT count(*) FROM confirmed_generations_0283 g JOIN
      (SELECT generation_id FROM direct_0295 UNION ALL SELECT generation_id FROM merge_0283) r USING(generation_id) WHERE g.valid_source)<>4
    OR (SELECT count(*) FROM generation_proofs_0280 g JOIN terminal_0295 t USING(generation_id)
      WHERE g.valid_source AND t.label<>'open')<>2
    OR (SELECT count(*) FROM activation_proofs_0280 proof JOIN
      (SELECT generation_id FROM direct_0295 UNION ALL SELECT generation_id FROM merge_0283
        UNION ALL SELECT generation_id FROM terminal_0295) r USING(generation_id) WHERE proof.valid_source)<>7
    OR (SELECT count(*) FROM end_manifest_0295 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
      WHERE (m.fact_count,m.fact_fingerprint,m.ended_at)=(e.fact_count,e.fact_fingerprint,e.ended_at_utc) AND m.fact_count>0)<>2
    OR EXISTS (SELECT FROM end_manifest_0295 m JOIN generation_proofs_0280 g USING(generation_id)
      WHERE m.fact_fingerprint IS NOT DISTINCT FROM g.current_fact_fingerprint)
    OR (SELECT count(*) FROM terminal_pending_0295 p JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE p.label<>'open' AND t.valid_source AND (p.generation_id,p.kind)=(t.generation_id,t.kind))<>4
    OR (SELECT count(*) FROM terminal_pending_0295 p JOIN app_data.personal_merge_unassigned_contact_facts_v1 f USING(pending_fact_id) WHERE p.label='open')<>1
    OR (SELECT count(*) FROM terminal_pending_0295 p JOIN app_data.personal_merge_unassigned_project_relationship_facts_v1 f USING(pending_fact_id) WHERE p.label='open')<>1
    OR EXISTS (SELECT FROM children_0283 h WHERE ((saved->CASE h.kind
      WHEN 'mixed' THEN 'app_private.personal_merge_mixed_resolution_requests_v1'
      WHEN 'entry' THEN 'app_private.personal_merge_mixed_project_entry_requests_v1'
      WHEN 'origin' THEN 'app_private.personal_merge_mixed_project_entry_origins_v1'
      ELSE h.kind END) @> jsonb_build_array(h.document)) IS NOT TRUE)
    OR EXISTS (SELECT FROM scope_0295 s LEFT JOIN artifact_rows_0278 r ON r.actor_id=s.app_user_id
      GROUP BY s.label HAVING count(*)<>CASE WHEN s.label='open' THEN 2 ELSE 10 END OR bool_and(r.valid_source) IS NOT TRUE)
  THEN RAISE EXCEPTION '0295 missing genuine sources, artifact ownership or retained open payload'; END IF;

  FOR a IN SELECT * FROM scope_0295 WHERE label<>'open' LOOP
    IF NOT EXISTS (SELECT FROM csv_0295 x JOIN direct_0295 d USING(label)
      JOIN merge_0283 m USING(label) JOIN terminal_0295 t USING(label)
      JOIN app_private.personal_target_csv_import_request_claims q ON (q.actor_app_user_id,q.request_id)=(a.app_user_id,x.request_id)
      WHERE x.label=a.label AND d.first_target=(x.created_targets->0->>'target_id')::uuid
        AND d.second_target=(x.created_targets->1->>'target_id')::uuid AND q.created_targets=x.created_targets
        AND cardinality(ARRAY(SELECT DISTINCT unnest(ARRAY[d.first_target,d.second_target,m.first_target,m.second_target,t.first_target,t.second_target])))=6
        AND (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 r
          WHERE (r.generation_id,r.promotion_target_id) IN ((d.generation_id,d.first_target),(d.generation_id,d.second_target)))=2
        AND app_private.personal_merge_contact_resolution_proof_v1(a.app_user_id,d.split_request_id)
        AND app_private.personal_merge_mixed_project_entry_resolution_proof_v1(a.app_user_id,m.mixed_request_id)
        AND app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,t.dispatch_request_id)
        AND NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 r WHERE r.workspace_id=a.workspace_id)
        AND (SELECT count(*) FROM app_data.promotion_targets p WHERE p.workspace_id=a.workspace_id AND p.status='active')=4
        AND (SELECT count(*) FROM app_data.promotion_targets p WHERE p.workspace_id=a.workspace_id AND p.status='anonymized')=2)
    THEN RAISE EXCEPTION '0295 CSV objects or three disjoint native contract roots differ for %',a.label; END IF;
    PERFORM pg_temp.replay_0295(a.label);
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0295 native same-number replay wrote business rows'; END IF;
END
$native$;

-- Synthetic recovery and receipt time only, preserving actual source
-- relations using the same coherent historical adjustment as 0287.
CREATE FUNCTION pg_temp.age_artifacts_0295(scope_actor uuid,scope_workspace uuid,elapsed interval)
RETURNS void LANGUAGE plpgsql AS $age$
BEGIN
  UPDATE app_data.promotion_target_assignments SET assigned_at=assigned_at-elapsed WHERE app_user_id=scope_actor;
  UPDATE app_data.promotion_target_access_events SET occurred_at=occurred_at-elapsed
  WHERE workspace_id=scope_workspace AND action IN ('viewed','created');
  UPDATE app_private.personal_target_csv_import_previews SET previewed_at_utc=previewed_at_utc-elapsed,
    expires_at_utc=expires_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_csv_import_request_claims SET completed_at_utc=completed_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_csv_import_audit_events SET occurred_at_utc=occurred_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_pair_preview_receipts SET previewed_at_utc=previewed_at_utc-elapsed,expires_at_utc=expires_at_utc-elapsed,
    first_retention_due_at_utc=first_retention_due_at_utc-elapsed,second_retention_due_at_utc=second_retention_due_at_utc-elapsed,
    merge_deadline_at_utc=merge_deadline_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_pair_preview_audit_events SET occurred_at_utc=occurred_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_merge_generations_v1 SET activated_at_utc=activated_at_utc-elapsed WHERE created_by_app_user_id=scope_actor;
  UPDATE app_private.personal_target_merge_activation_requests_v1 SET activated_at_utc=activated_at_utc-elapsed WHERE actor_app_user_id=scope_actor;
  UPDATE app_private.personal_target_merge_activation_audit_v1 SET occurred_at_utc=occurred_at_utc-elapsed WHERE actor_app_user_id=scope_actor;
END
$age$;
