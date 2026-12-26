-- A failed/skipped child keeps its original outcome. Its immutable root
-- must independently reach one later terminal operation before clearance.
CREATE TEMP VIEW dispatch_units_0301 AS
SELECT u.*,r.workspace_id,r.project_id,r.selected_at_utc,r.completed_at_utc,
  app_private.personal_target_expiry_dispatch_receipt_valid_v1(r.actor_app_user_id,r.request_id) AS parent_valid
FROM app_private.personal_target_expiry_dispatch_units_v1 u
JOIN app_private.personal_target_expiry_dispatch_requests_v1 r USING(actor_app_user_id,request_id);

CREATE TEMP VIEW dispatch_success_0301 AS
SELECT u.*,
  (u.parent_valid AND u.processed_at_utc BETWEEN u.selected_at_utc AND u.completed_at_utc
    AND (SELECT count(*) FROM dispatch_units_0301 other WHERE other.actor_app_user_id=u.actor_app_user_id
      AND other.generation_id IS NOT DISTINCT FROM u.generation_id
      AND other.promotion_target_id IS NOT DISTINCT FROM u.promotion_target_id AND other.outcome='expired')=1
    AND CASE WHEN u.generation_id IS NOT NULL THEN EXISTS (
      SELECT FROM app_private.personal_target_merge_end_events_v1 e
      WHERE (e.generation_id,e.actor_app_user_id,e.workspace_id,e.project_id,e.request_id,e.ended_at_utc)
        =(u.generation_id,u.actor_app_user_id,u.workspace_id,u.project_id,u.child_request_id,u.processed_at_utc)
        AND e.operation='personal_target_known_source_merge_expire' AND e.reason='retention_expired'
        AND e.outcome='ended' AND e.target_count=2)
    ELSE (SELECT count(*) FROM app_data.promotion_target_retention_events e
      WHERE e.promotion_target_id=u.promotion_target_id AND e.event_type='anonymized')=1
      AND EXISTS (SELECT FROM app_data.promotion_target_retention_events e
        JOIN app_data.promotion_targets t USING(promotion_target_id)
        WHERE (e.promotion_target_id,e.actor_app_user_id,e.workspace_id,e.occurred_at)
          =(u.promotion_target_id,u.actor_app_user_id,u.workspace_id,u.processed_at_utc)
          AND e.event_type='anonymized' AND e.reason='retention_expired'
          AND e.mutation_id='owner-expiry-v1:'||u.child_request_id::text
          AND (t.workspace_id,t.created_by_app_user_id,t.anonymized_at)=(e.workspace_id,e.actor_app_user_id,e.occurred_at)
          AND t.status='anonymized' AND t.anonymization_reason='retention_expired')
    END) AS terminal_valid
FROM dispatch_units_0301 u WHERE u.outcome='expired';

CREATE TEMP VIEW dispatch_closure_0301 AS
SELECT s.actor_app_user_id,s.request_id,s.unit_ordinal,s.child_request_id,s.outcome,
  s.generation_id,s.promotion_target_id,s.request_id AS ending_request_id,s.child_request_id AS ending_child_id,
  s.terminal_valid AS valid_source
FROM dispatch_success_0301 s
UNION ALL
SELECT u.actor_app_user_id,u.request_id,u.unit_ordinal,u.child_request_id,u.outcome,
  u.generation_id,u.promotion_target_id,s.request_id,s.child_request_id,
  (u.parent_valid AND s.terminal_valid
    AND NOT EXISTS (SELECT FROM app_private.personal_target_merge_end_events_v1 e
      WHERE (e.actor_app_user_id,e.request_id)=(u.actor_app_user_id,u.child_request_id))
    AND NOT EXISTS (SELECT FROM app_data.promotion_target_retention_events e WHERE e.actor_app_user_id=u.actor_app_user_id
      AND (e.mutation_id='owner-expiry-v1:'||u.child_request_id::text
        OR starts_with(e.mutation_id,'merge-expired:'||u.child_request_id::text||':')))) AS valid_source
FROM dispatch_units_0301 u
LEFT JOIN dispatch_success_0301 s ON (s.actor_app_user_id,s.workspace_id,s.project_id)=(u.actor_app_user_id,u.workspace_id,u.project_id)
  AND s.generation_id IS NOT DISTINCT FROM u.generation_id
  AND s.promotion_target_id IS NOT DISTINCT FROM u.promotion_target_id
  AND s.request_id<>u.request_id AND s.selected_at_utc>u.completed_at_utc
WHERE u.outcome IN ('failed','skipped');

-- This experimental transaction preserves the default 0280 implementation.
-- Replace only its all-success gates. All native receipt checks, reverse
-- scope checks, generation checks and exact deletion authorizations remain.
DO $candidate$
DECLARE original pg_proc%ROWTYPE; revised text;
  unit_gate constant text:='OR u.outcome<>''expired'' OR (u.generation_id';
  unit_check constant text:=$unit$OR NOT EXISTS (SELECT FROM pg_temp.dispatch_closure_0301 p
          WHERE (p.actor_app_user_id,p.request_id,p.unit_ordinal)=(u.actor_app_user_id,u.request_id,u.unit_ordinal) AND p.valid_source)
        OR (u.generation_id$unit$;
  parent_gate constant text:='OR r.unit_count<>r.expired_count OR NOT app_private.personal_target_expiry_dispatch_receipt_valid_v1';
  parent_check constant text:=$parent$OR (r.unit_count<>r.expired_count AND r.unit_count<>(SELECT count(*) FROM pg_temp.dispatch_closure_0301 p
          WHERE (p.actor_app_user_id,p.request_id)=(r.actor_app_user_id,r.request_id) AND p.valid_source))
        OR NOT app_private.personal_target_expiry_dispatch_receipt_valid_v1$parent$;
  anchor constant text:=$anchor$  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='pg_temp.clear_terminal_merge_0280(uuid,uuid[],uuid[])'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,unit_gate,''))<>length(unit_gate)
    OR length(original.prosrc)-length(replace(original.prosrc,parent_gate,''))<>length(parent_gate)
  THEN RAISE EXCEPTION '0301 strict 0280 dispatch gate changed'; END IF;
  revised:=replace(replace(original.prosrc,unit_gate,unit_check),parent_gate,parent_check);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0301 0280 candidate metadata changed'; END IF;

  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0301 workspace fence hook changed'; END IF;
  revised:=replace(original.prosrc,anchor,
    '  PERFORM pg_temp.clear_terminal_merge_0280(trusted_app_user_id,workspace_ids,project_ids);'||E'\n'||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0301 workspace hook metadata changed'; END IF;
END
$candidate$;
