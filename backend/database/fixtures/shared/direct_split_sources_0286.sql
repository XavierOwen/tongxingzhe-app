-- Reuse the common independent roots, then select the three direct contracts.
-- The mixed-v2 path and incompatible receipt families are excluded.
\if :{?mixed_reuse_0290}
-- The caller has already loaded and preserved the mixed source views.
\else
\ir confirmed_split_sources_0283.sql
\endif

CREATE OR REPLACE TEMP VIEW confirmed_generations_0283 AS
SELECT g.generation_id,g.created_by_app_user_id AS actor_id,g.workspace_id,g.target_ids,g.target_type,
  e.project_id,e.request_id,e.ended_at_utc,g.activated_at_utc,
  (e.actor_app_user_id=g.created_by_app_user_id AND e.workspace_id=g.workspace_id
    AND e.operation='personal_target_known_source_merge_end' AND e.reason='known_source_split' AND e.outcome='ended'
    AND e.ended_at_utc>=g.activated_at_utc AND e.target_count=2
    AND e.fact_count=g.current_fact_count AND e.fact_fingerprint=g.current_fact_fingerprint
    AND w.workspace_kind='personal' AND w.personal_owner_app_user_id=g.created_by_app_user_id AND p.workspace_id=g.workspace_id
    AND cardinality(g.target_ids)=2 AND NOT EXISTS (
      SELECT FROM app_private.personal_target_merge_generation_members_v1 m
      LEFT JOIN app_data.promotion_targets t USING(promotion_target_id)
      WHERE m.generation_id=g.generation_id AND (m.workspace_id=g.workspace_id AND m.target_type=g.target_type
        AND t.workspace_id=g.workspace_id AND t.target_type=g.target_type AND t.created_by_app_user_id=g.created_by_app_user_id
        AND t.status='active') IS NOT TRUE)
    AND NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 a WHERE a.generation_id=g.generation_id)
    AND e.fact_count>0
    AND NOT EXISTS (SELECT FROM app_private.personal_merge_mixed_resolution_requests_v1 r WHERE r.generation_id=g.generation_id)
    AND NOT EXISTS (SELECT FROM app_private.personal_merge_mixed_project_entry_requests_v1 r WHERE r.generation_id=g.generation_id)
    AND CASE
      WHEN cr.request_id IS NULL AND pr.request_id IS NULL THEN
        NOT EXISTS (SELECT FROM app_private.personal_merge_unassigned_contact_requests_v1 r WHERE r.generation_id=g.generation_id)
        AND NOT EXISTS (SELECT FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 r WHERE r.generation_id=g.generation_id)
      WHEN cr.request_id IS NOT NULL AND pr.request_id IS NULL THEN
        (cr.actor_app_user_id,cr.request_id,cr.workspace_id,cr.project_id)=(e.actor_app_user_id,e.request_id,e.workspace_id,e.project_id)
        AND NOT EXISTS (SELECT FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 r WHERE r.generation_id=g.generation_id)
        AND app_private.personal_merge_contact_resolution_proof_v1(cr.actor_app_user_id,cr.request_id)
      WHEN pr.request_id IS NOT NULL AND cr.request_id IS NULL THEN
        (pr.actor_app_user_id,pr.request_id,pr.workspace_id,pr.project_id)=(e.actor_app_user_id,e.request_id,e.workspace_id,e.project_id)
        AND NOT EXISTS (SELECT FROM app_private.personal_merge_unassigned_contact_requests_v1 r WHERE r.generation_id=g.generation_id)
        AND app_private.personal_merge_project_relationship_resolution_proof_v1(pr.actor_app_user_id,pr.request_id)
      ELSE false END) AS valid_source
FROM generation_proofs_0280 g
LEFT JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
LEFT JOIN app_private.personal_merge_contact_resolution_requests_v1 cr USING(generation_id)
LEFT JOIN app_private.personal_merge_project_relationship_resolution_requests_v1 pr USING(generation_id)
LEFT JOIN app_data.workspaces w ON w.workspace_id=g.workspace_id
LEFT JOIN app_data.projects p ON p.project_id=e.project_id;

CREATE OR REPLACE TEMP VIEW child_roots_0283 AS
WITH identifiers AS (
  SELECT r.*,(r.document->>'actor_app_user_id')::uuid AS actor_id,(r.document->>'request_id')::uuid AS request_id,
    (r.document->>'project_id')::uuid AS project_id,(r.document->>'source_target_id')::uuid AS target_id,
    (r.document->>'original_merge_generation_id')::uuid AS original_generation_id,
    r.document->>'contact_id' AS contact_id,(r.document->>'contact_identity_key')::bigint AS contact_key,
    coalesce(r.document->>'pending_fact_id',r.document->>'selected_pending_fact_id')::uuid AS pending_id
  FROM split_children_0283 r
)
SELECT i.*,e.generation_id,e.workspace_id AS parent_workspace,c.workspace_id AS contact_workspace,
  c.app_user_id AS contact_actor,c.project_id AS contact_project,kc.workspace_id AS key_workspace,kc.app_user_id AS key_actor,
  cp.generation_id AS contact_pending_generation,pp.generation_id AS project_pending_generation,
  (i.supported AND i.relation_id<>'app_private.personal_merge_mixed_project_entry_origins_v1'::regclass
    AND e.actor_app_user_id=i.actor_id AND e.request_id=i.request_id
    AND CASE WHEN i.family='contact' THEN
      c.app_user_id=i.actor_id AND c.workspace_id=e.workspace_id
      AND k.contact_id=i.contact_id AND k.contact_identity_key=i.contact_key
      AND (i.pending_id IS NULL OR (cp.actor_app_user_id=i.actor_id AND cp.workspace_id=e.workspace_id
        AND cp.generation_id=e.generation_id AND cp.contact_id=i.contact_id AND cp.project_id=c.project_id))
    ELSE p.workspace_id=e.workspace_id AND t.workspace_id=e.workspace_id AND t.created_by_app_user_id=i.actor_id
      AND (i.original_generation_id IS NULL OR i.original_generation_id=e.generation_id)
      AND (i.pending_id IS NULL OR (pp.actor_app_user_id=i.actor_id AND pp.workspace_id=e.workspace_id
        AND pp.generation_id=e.generation_id AND pp.project_id=i.project_id))
    END
    AND (i.target_id IS NULL OR EXISTS (
      SELECT FROM app_private.personal_target_merge_generation_members_v1 m
      WHERE m.generation_id=e.generation_id AND m.workspace_id=e.workspace_id AND m.promotion_target_id=i.target_id))) AS valid_source
FROM identifiers i
LEFT JOIN (
  SELECT 'contact'::text AS family,actor_app_user_id,request_id,generation_id,workspace_id
  FROM app_private.personal_merge_contact_resolution_requests_v1
  UNION ALL SELECT 'project',actor_app_user_id,request_id,generation_id,workspace_id
  FROM app_private.personal_merge_project_relationship_resolution_requests_v1
) e ON (e.actor_app_user_id,e.request_id,e.family)=(i.actor_id,i.request_id,i.family)
LEFT JOIN app_data.contacts c ON c.contact_id=i.contact_id
LEFT JOIN app_private.personal_merge_contact_keys_v1 k ON k.contact_identity_key=i.contact_key
LEFT JOIN app_data.contacts kc ON kc.contact_id=k.contact_id
LEFT JOIN app_data.projects p ON p.project_id=i.project_id
LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=i.target_id
LEFT JOIN app_private.personal_merge_unassigned_contact_requests_v1 cp ON i.family='contact' AND cp.pending_fact_id=i.pending_id
LEFT JOIN app_private.personal_merge_unassigned_project_relationship_requests_v1 pp ON i.family='project' AND pp.pending_fact_id=i.pending_id;
