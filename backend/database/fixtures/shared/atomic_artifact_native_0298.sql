\ir personal_artifact_sources_0278.sql
\ir terminal_merge_sources_0280.sql

CREATE FUNCTION pg_temp.replay_personal_0298(requested_label text) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE s record; x record; t record; result record; dispatch_result jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0298 WHERE label=requested_label;
  SELECT * INTO STRICT x FROM imports_0298 WHERE label=requested_label;
  SELECT * INTO STRICT t FROM terminal_0298 WHERE label=requested_label;
  SELECT * INTO STRICT result FROM app_data.confirm_personal_target_csv_import_v1(s.issuer,s.subject,s.project_id,x.preview_id,
    x.request_id,x.requested_rows,x.actions);
  IF result.outcome<>'confirmed' OR result.created_count<>2 OR result.created_targets IS DISTINCT FROM x.created_targets
    OR app_private.activate_personal_target_merge_generation_v2(s.app_user_id,s.project_id,t.activation_request_id,
      t.preview_id,t.first_target,t.first_target,t.second_target,t.first_target) IS DISTINCT FROM t.generation_id
  THEN RAISE EXCEPTION '0298 original CSV or activation replay differs for %',requested_label; END IF;
  SELECT jsonb_agg(to_jsonb(q) ORDER BY q.unit_kind,q.unit_id) INTO dispatch_result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(s.app_user_id,s.workspace_id,s.project_id,t.dispatch_request_id) q;
  IF dispatch_result IS DISTINCT FROM t.dispatch_result
  THEN RAISE EXCEPTION '0298 original retention replay differs for %',requested_label; END IF;
END
$replay$;

DO $native$
DECLARE c record; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  IF (SELECT count(*) FROM scope_0298)<>2 OR (SELECT count(*) FROM imports_0298)<>2
    OR (SELECT count(*) FROM terminal_0298)<>2 OR (SELECT count(*) FROM pending_0298)<>4
    OR (SELECT count(DISTINCT request_id) FROM imports_0298)<>1
    OR (SELECT count(DISTINCT activation_request_id) FROM terminal_0298)<>1
    OR (SELECT count(DISTINCT dispatch_request_id) FROM terminal_0298)<>1
    OR (SELECT count(*) FROM terminal_0298 t JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 a USING(generation_id) WHERE g.valid_source AND a.valid_source)<>2
    OR (SELECT count(*) FROM pending_0298 p JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE t.valid_source AND (p.kind,p.generation_id)=(t.kind,t.generation_id))<>4
    OR (SELECT count(*) FROM end_manifest_0298 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
      WHERE (m.fact_count,m.fact_fingerprint,m.ended_at)=(e.fact_count,e.fact_fingerprint,e.ended_at_utc) AND m.fact_count>0)<>2
    OR EXISTS (SELECT FROM end_manifest_0298 m JOIN generation_proofs_0280 g USING(generation_id)
      WHERE m.fact_fingerprint IS NOT DISTINCT FROM g.current_fact_fingerprint)
    OR EXISTS (SELECT FROM scope_0298 s LEFT JOIN artifact_rows_0278 r ON r.actor_id=s.app_user_id
      GROUP BY s.label HAVING count(*)<>6 OR bool_and(r.valid_source) IS NOT TRUE)
  THEN RAISE EXCEPTION '0298 genuine CSV, merge and retention sources incomplete'; END IF;
  FOR c IN TABLE scope_0298 LOOP
    IF NOT EXISTS (SELECT FROM imports_0298 x JOIN terminal_0298 t USING(label)
      JOIN app_private.personal_target_csv_import_request_claims q ON (q.actor_app_user_id,q.request_id)=(c.app_user_id,x.request_id)
      WHERE x.label=c.label AND t.first_target=(x.created_targets->0->>'target_id')::uuid
        AND t.second_target=(x.created_targets->1->>'target_id')::uuid AND q.created_targets=x.created_targets
        AND (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 r
          WHERE (r.generation_id,r.promotion_target_id) IN ((t.generation_id,t.first_target),(t.generation_id,t.second_target)))=2
        AND app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,t.dispatch_request_id))
    THEN RAISE EXCEPTION '0298 imported objects not the actual terminal generation for %',c.label; END IF;
    PERFORM pg_temp.replay_personal_0298(c.label);
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0298 genuine same-number private replay wrote data'; END IF;
END
$native$;

-- Emulate the old personal artifact clock coherently, without shifting
-- this actor's independent organization assignments or other history.
CREATE FUNCTION pg_temp.age_personal_0298(scope_actor uuid,scope_workspace uuid,elapsed interval)
RETURNS void LANGUAGE plpgsql AS $age$
BEGIN
  UPDATE app_data.promotion_target_assignments a SET assigned_at=a.assigned_at-elapsed
  FROM app_data.promotion_targets t WHERE t.promotion_target_id=a.promotion_target_id
    AND t.workspace_id=scope_workspace AND a.app_user_id=scope_actor;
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
  UPDATE app_private.personal_target_merge_generations_v1 SET activated_at_utc=activated_at_utc-elapsed
  WHERE created_by_app_user_id=scope_actor AND workspace_id=scope_workspace;
  UPDATE app_private.personal_target_merge_activation_requests_v1 SET activated_at_utc=activated_at_utc-elapsed
  WHERE actor_app_user_id=scope_actor AND workspace_id=scope_workspace;
  UPDATE app_private.personal_target_merge_activation_audit_v1 SET occurred_at_utc=occurred_at_utc-elapsed
  WHERE actor_app_user_id=scope_actor AND workspace_id=scope_workspace;
END
$age$;
