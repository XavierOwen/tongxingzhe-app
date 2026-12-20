-- Test-only candidate. The original account/workspace/merge fence and
-- downstream 0222–0224 checks still run within the same transaction.
CREATE TEMP TABLE clear_order_0283(ordinal integer PRIMARY KEY,relation_id regclass UNIQUE);
INSERT INTO clear_order_0283 VALUES
  (1,'app_private.personal_merge_mixed_project_entry_origins_v1'),
  (2,'app_private.personal_merge_mixed_project_entry_requests_v1'),
  (3,'app_private.personal_merge_mixed_resolution_requests_v1'),
  (4,'app_private.personal_merge_contact_current_choices_v1'),
  (5,'app_private.personal_merge_contact_current_revisions_v1'),
  (6,'app_private.personal_merge_project_relationship_current_choices_v1'),
  (7,'app_private.personal_merge_contact_history_applications_v1'),
  (8,'app_private.personal_merge_project_relationship_history_applications_v1'),
  (9,'app_private.personal_merge_contact_resolution_requests_v1'),
  (10,'app_private.personal_merge_project_relationship_resolution_requests_v1'),
  (11,'app_private.personal_merge_unassigned_contact_requests_v1'),
  (12,'app_private.personal_merge_unassigned_project_relationship_requests_v1'),
  (13,'app_private.personal_target_pair_preview_audit_events'),
  (14,'app_private.personal_target_merge_activation_audit_v1'),
  (15,'app_private.personal_target_merge_activation_requests_v1'),
  (16,'app_private.personal_target_merge_end_events_v1'),
  (17,'app_private.personal_target_merge_generation_members_v1'),
  (18,'app_private.personal_target_merge_generations_v1');
CREATE TEMP TABLE clearance_0283(relation_id oid,document jsonb,PRIMARY KEY(relation_id,document)) ON COMMIT DROP;
CREATE TEMP TABLE links_0283(contact_id text,revision_number integer,target_id uuid,document jsonb,
  PRIMARY KEY(contact_id,revision_number,target_id)) ON COMMIT DROP;
CREATE TEMP TABLE groups_0283(target_id uuid,project_id uuid,PRIMARY KEY(target_id,project_id)) ON COMMIT DROP;

DO $guards$
DECLARE routine regprocedure; original pg_proc%ROWTYPE; revised text; anchor constant text:=E'\nBEGIN\n';
  branch constant text:=$branch$
  IF TG_OP='DELETE' AND EXISTS (SELECT FROM pg_temp.clear_order_0283 o WHERE o.relation_id=TG_RELID) THEN
    DELETE FROM pg_temp.clearance_0283 k WHERE k.relation_id=TG_RELID AND k.document=to_jsonb(OLD);
    IF FOUND THEN RETURN OLD; END IF;
  END IF;
$branch$;
BEGIN
  FOREACH routine IN ARRAY ARRAY[
    'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
    'app_data.reject_promotion_target_audit_mutation()'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=routine;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
    THEN RAISE EXCEPTION '0283 immutable guard anchor changed'; END IF;
    revised:=replace(original.prosrc,anchor,anchor||branch);
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
    IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=routine AND p.prosrc=revised
      AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0283 immutable guard metadata changed'; END IF;
  END LOOP;
END
$guards$;

CREATE TEMP VIEW confirmation_requests_0283 AS
SELECT r.tableoid AS relation_id,r.generation_id,r.actor_app_user_id AS actor_id,r.request_id,r.workspace_id,r.project_id,to_jsonb(r) AS document
FROM app_private.personal_merge_mixed_project_entry_requests_v1 r
UNION ALL SELECT r.tableoid,r.generation_id,r.actor_app_user_id,r.request_id,NULL,NULL,to_jsonb(r)
FROM app_private.personal_merge_mixed_resolution_requests_v1 r
UNION ALL SELECT r.tableoid,r.generation_id,r.actor_app_user_id,r.request_id,r.workspace_id,r.project_id,to_jsonb(r)
FROM app_private.personal_merge_contact_resolution_requests_v1 r
UNION ALL SELECT r.tableoid,r.generation_id,r.actor_app_user_id,r.request_id,r.workspace_id,r.project_id,to_jsonb(r)
FROM app_private.personal_merge_project_relationship_resolution_requests_v1 r;

CREATE FUNCTION pg_temp.clear_confirmed_split_0283(actor uuid,workspaces uuid[],projects uuid[],
  deferred_terminal_generations uuid[] DEFAULT ARRAY[]::uuid[]) RETURNS void LANGUAGE plpgsql AS $candidate$
DECLARE targets uuid[]; generations uuid[]; item record; expected bigint; actual bigint;
BEGIN
  targets:=ARRAY(SELECT promotion_target_id FROM app_data.promotion_targets WHERE workspace_id=ANY(workspaces));
  generations:=ARRAY(SELECT DISTINCT r.generation_id FROM generation_refs_0280 r
    WHERE r.generation_id IS NOT NULL AND NOT r.generation_id=ANY(deferred_terminal_generations)
      AND (r.actor_id=actor OR r.workspace_id=ANY(workspaces)
      OR r.project_id=ANY(projects) OR r.target_id=ANY(targets)));

  IF cardinality(generations)<>(SELECT count(*) FROM confirmed_generations_0283 WHERE generation_id=ANY(generations))
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.generation_id=ANY(generations)
      AND ((r.actor_id IS NOT NULL AND r.actor_id<>actor) OR (r.workspace_id IS NOT NULL AND NOT r.workspace_id=ANY(workspaces))
        OR (r.project_id IS NOT NULL AND NOT r.project_id=ANY(projects)) OR (r.target_id IS NOT NULL AND NOT r.target_id=ANY(targets))
        OR r.role IN ('active_member','contact_confirmation','project_entry_resolution','contact_purge','project_purge',
          'dispatch_unit','institution_relationship','institution_revision')))
    OR EXISTS (SELECT FROM confirmed_generations_0283 g WHERE g.generation_id=ANY(generations)
      AND (g.actor_id<>actor OR NOT g.workspace_id=ANY(workspaces) OR g.valid_source IS NOT TRUE))
    OR EXISTS (SELECT FROM confirmation_requests_0283 r JOIN confirmed_generations_0283 g USING(generation_id)
      WHERE r.generation_id=ANY(generations) AND (r.actor_id,r.request_id) IS DISTINCT FROM (g.actor_id,g.request_id))
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 r
      WHERE cardinality(deferred_terminal_generations)=0
        AND (r.actor_app_user_id=actor OR r.workspace_id=ANY(workspaces) OR r.project_id=ANY(projects)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0283 unverified confirmed split'; END IF;

  -- Exact pending headers belong to the complete mixed application. Payloads
  -- were consumed by the real writer; a restored payload or retention-purge
  -- path belongs to another state and must be rejected.
  IF EXISTS (SELECT FROM app_private.personal_merge_unassigned_contact_requests_v1 h
    JOIN confirmed_generations_0283 g USING(generation_id)
    LEFT JOIN app_data.contacts c USING(contact_id)
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(h.contact_id,h.revision_number)
    LEFT JOIN app_data.personal_merge_unassigned_contact_facts_v1 f USING(pending_fact_id)
    WHERE h.generation_id=ANY(generations) AND ((h.actor_app_user_id,h.workspace_id,h.project_id)=(c.app_user_id,c.workspace_id,c.project_id)
      AND h.actor_app_user_id=actor AND h.workspace_id=g.workspace_id AND h.project_id=ANY(projects) AND h.target_type=g.target_type
      AND h.staged_at_utc>=g.activated_at_utc AND h.staged_at_utc<=g.ended_at_utc AND v.revised_by_app_user_id=actor
      AND f.pending_fact_id IS NULL AND EXISTS (SELECT FROM app_private.personal_merge_contact_history_applications_v1 x
        WHERE (x.actor_app_user_id,x.request_id,x.pending_fact_id,x.contact_id,x.original_revision_number)
          =(actor,g.request_id,h.pending_fact_id,h.contact_id,h.revision_number))) IS NOT TRUE)
    OR EXISTS (SELECT FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 h
    JOIN confirmed_generations_0283 g USING(generation_id)
    LEFT JOIN app_data.projects p ON p.project_id=h.project_id
    LEFT JOIN app_data.personal_merge_unassigned_project_relationship_facts_v1 f USING(pending_fact_id)
    WHERE h.generation_id=ANY(generations) AND (h.actor_app_user_id=actor AND h.workspace_id=g.workspace_id
      AND p.workspace_id=g.workspace_id AND h.project_id=ANY(projects) AND h.target_type=g.target_type
      AND h.staged_at_utc>=g.activated_at_utc AND h.staged_at_utc<=g.ended_at_utc AND f.pending_fact_id IS NULL
      AND EXISTS (SELECT FROM app_private.personal_merge_project_relationship_history_applications_v1 x
        WHERE (x.actor_app_user_id,x.request_id,x.pending_fact_id,x.project_id)=(actor,g.request_id,h.pending_fact_id,h.project_id))) IS NOT TRUE)
    OR EXISTS (SELECT FROM child_roots_0283 r
      WHERE (r.actor_id=actor OR r.generation_id=ANY(generations) OR r.original_generation_id=ANY(generations)
        OR r.parent_workspace=ANY(workspaces) OR r.contact_workspace=ANY(workspaces) OR r.contact_actor=actor
        OR r.key_workspace=ANY(workspaces) OR r.key_actor=actor OR r.project_id=ANY(projects) OR r.contact_project=ANY(projects)
        OR r.target_id=ANY(targets) OR r.contact_pending_generation=ANY(generations) OR r.project_pending_generation=ANY(generations))
      AND (r.actor_id=actor AND r.generation_id=ANY(generations) AND r.parent_workspace=ANY(workspaces)
        AND (r.project_id IS NULL OR r.project_id=ANY(projects)) AND (r.contact_project IS NULL OR r.contact_project=ANY(projects))
        AND (r.target_id IS NULL OR r.target_id=ANY(targets)) AND r.valid_source) IS NOT TRUE)
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN app_data.contacts c USING(contact_id)
      WHERE (c.workspace_id=ANY(workspaces) OR c.app_user_id=actor)
      AND NOT EXISTS (SELECT FROM child_roots_0283 r WHERE r.contact_id=k.contact_id
        AND r.contact_key=k.contact_identity_key AND r.actor_id=actor AND r.generation_id=ANY(generations) AND r.valid_source))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0283 inconsistent split receipt scope'; END IF;

  -- The actual confirmed preview receipt is still present in this candidate.
  -- In the joint fixture, only confirmed receipts are removed here; deferred
  -- terminal activation/preview and dispatch chains undergo the original 0280
  -- checks immediately afterwards in the same account-expiry transaction.
  IF EXISTS (SELECT FROM activation_proofs_0280 r WHERE r.generation_id=ANY(generations)
      AND (r.valid_source IS NOT TRUE OR NOT EXISTS (
        SELECT FROM app_private.personal_target_pair_preview_receipts p WHERE p.preview_id=r.preview_id)))
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts p
      WHERE (p.actor_app_user_id=actor OR p.workspace_id=ANY(workspaces) OR p.first_target_id=ANY(targets) OR p.second_target_id=ANY(targets))
        AND NOT EXISTS (SELECT FROM activation_proofs_0280 r WHERE r.preview_id=p.preview_id AND r.generation_id=ANY(generations||deferred_terminal_generations)
          AND r.actor_id=actor AND r.valid_source))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_activation_audit_v1 e
      WHERE (e.actor_app_user_id=actor OR e.workspace_id=ANY(workspaces)) AND NOT EXISTS (
        SELECT FROM app_private.personal_target_merge_activation_requests_v1 a WHERE (a.actor_app_user_id,a.request_id,a.workspace_id)
          =(e.actor_app_user_id,e.request_id,e.workspace_id) AND a.generation_id=ANY(generations||deferred_terminal_generations)))
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events e
      WHERE (e.actor_app_user_id=actor OR e.workspace_id=ANY(workspaces)) AND (e.actor_app_user_id<>actor OR NOT e.workspace_id=ANY(workspaces)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0283 inconsistent activation or preview source'; END IF;

  INSERT INTO links_0283 SELECT contact_id,revision_number,promotion_target_id,to_jsonb(l)
  FROM app_data.contact_target_links l WHERE l.merge_generation_id=ANY(generations);
  INSERT INTO groups_0283
  SELECT promotion_target_id,project_id FROM app_data.promotion_target_project_relationships WHERE merge_generation_id=ANY(generations)
  UNION SELECT promotion_target_id,project_id FROM app_data.promotion_target_relationship_revisions WHERE merge_generation_id=ANY(generations);

  -- A manifest hashes known-source metadata, including keys. Independently
  -- check the actual historical target-link snapshot and the entire
  -- relationship projection/revision group before early group deletion.
  IF EXISTS (SELECT FROM links_0283 b JOIN app_data.contact_target_links l
      ON (l.contact_id,l.revision_number,l.promotion_target_id)=(b.contact_id,b.revision_number,b.target_id)
    LEFT JOIN app_data.contacts c ON c.contact_id=l.contact_id LEFT JOIN app_data.projects p ON p.project_id=c.project_id
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(l.contact_id,l.revision_number)
    LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=l.promotion_target_id
    WHERE (c.app_user_id=actor AND c.workspace_id=ANY(workspaces) AND c.project_id=ANY(projects)
      AND t.workspace_id=c.workspace_id AND p.workspace_id=c.workspace_id AND t.created_by_app_user_id=actor AND v.revised_by_app_user_id=actor
      AND pg_temp.bound_member_0280(l.merge_generation_id,l.promotion_target_id,c.workspace_id,generations)
      AND (SELECT count(*)=1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v.snapshot->'targetLinks')='array'
        THEN v.snapshot->'targetLinks' ELSE '[]'::jsonb END) link WHERE link->>'targetId'=l.promotion_target_id::text)
      AND (SELECT count(*)=1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v.snapshot->'targetLinks')='array'
        THEN v.snapshot->'targetLinks' ELSE '[]'::jsonb END) link
        WHERE link @> jsonb_build_object('targetId',l.promotion_target_id,'targetType',t.target_type,'responseLevel',l.response_level,
          'followUpConsent',l.follow_up_consent,'institutionRepresentativeConfirmed',l.institution_representative_confirmed,
          'confirmStageZero',l.confirmed_project_entry))) IS NOT TRUE)
    OR EXISTS (SELECT FROM groups_0283 b LEFT JOIN app_data.promotion_target_project_relationships p
      ON (p.promotion_target_id,p.project_id)=(b.target_id,b.project_id)
      LEFT JOIN app_data.projects j ON j.project_id=b.project_id LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=b.target_id
      LEFT JOIN app_data.promotion_target_relationship_revisions first ON (first.promotion_target_id,first.project_id,first.revision_number)=(b.target_id,b.project_id,1)
      LEFT JOIN app_data.promotion_target_relationship_revisions last ON (last.promotion_target_id,last.project_id,last.revision_number)=(b.target_id,b.project_id,p.current_revision)
      WHERE (t.workspace_id=ANY(workspaces) AND j.workspace_id=t.workspace_id AND b.project_id=ANY(projects)
        AND t.created_by_app_user_id=actor AND p.established_by_app_user_id=actor AND p.updated_by_app_user_id=actor
        AND first.changed_by_app_user_id=actor AND last.changed_by_app_user_id=actor
        AND first.old_stage IS NULL AND first.old_lifecycle_status IS NULL
        AND (SELECT count(*) FROM app_data.promotion_target_relationship_revisions v
          WHERE (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id))=p.current_revision
        AND NOT EXISTS (SELECT FROM app_data.promotion_target_relationship_revisions v
          WHERE (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id) AND v.revision_number>p.current_revision)
        AND (p.current_stage,p.current_lifecycle_status,p.current_follow_up_note) IS NOT DISTINCT FROM (last.new_stage,last.new_lifecycle_status,last.follow_up_note)
        AND pg_temp.bound_member_0280(p.merge_generation_id,p.promotion_target_id,t.workspace_id,generations)) IS NOT TRUE)
    OR EXISTS (SELECT FROM groups_0283 b JOIN app_data.promotion_target_relationship_revisions v
      ON (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id) JOIN app_data.promotion_targets t USING(promotion_target_id)
      WHERE (v.changed_by_app_user_id=actor AND v.resolved_conflict_id IS NULL
        AND pg_temp.bound_member_0280(v.merge_generation_id,v.promotion_target_id,t.workspace_id,generations)) IS NOT TRUE)
    OR EXISTS (SELECT FROM groups_0283 b JOIN app_data.promotion_target_relationship_conflicts c
      ON (c.promotion_target_id,c.project_id)=(b.target_id,b.project_id))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0283 inconsistent bound split facts'; END IF;

  -- Every private row is selected from a verified parent or scope before
  -- deleting it. The original immutable guards consume its exact document.
  INSERT INTO clearance_0283
  SELECT r.relation_id,r.document FROM child_roots_0283 r WHERE r.actor_id=actor AND r.generation_id=ANY(generations)
  UNION ALL SELECT r.relation_id,r.document FROM confirmation_requests_0283 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_merge_unassigned_contact_requests_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_pair_preview_audit_events r WHERE r.actor_app_user_id=actor AND r.workspace_id=ANY(workspaces)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_merge_activation_audit_v1 r
    JOIN app_private.personal_target_merge_activation_requests_v1 a USING(actor_app_user_id,request_id) WHERE a.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_merge_activation_requests_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_merge_end_events_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_merge_generation_members_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_merge_generations_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,to_jsonb(r) FROM app_private.personal_target_pair_preview_receipts r
    JOIN app_private.personal_target_merge_activation_requests_v1 a USING(preview_id) WHERE a.generation_id=ANY(generations)
  UNION ALL SELECT k.tableoid,to_jsonb(k) FROM app_private.personal_merge_contact_keys_v1 k
    JOIN app_data.contacts c USING(contact_id) WHERE c.app_user_id=actor AND c.workspace_id=ANY(workspaces);
  DELETE FROM app_private.personal_target_pair_preview_receipts p USING clearance_0283 k
  WHERE k.relation_id=p.tableoid AND k.document=to_jsonb(p);
  GET DIAGNOSTICS actual=ROW_COUNT;
  DELETE FROM clearance_0283 WHERE relation_id='app_private.personal_target_pair_preview_receipts'::regclass;
  GET DIAGNOSTICS expected=ROW_COUNT;
  IF actual<>expected THEN RAISE EXCEPTION '0283 preview exact clearance differs'; END IF;

  FOR item IN SELECT * FROM clear_order_0283 WHERE ordinal<=16 ORDER BY ordinal LOOP
    SELECT count(*) INTO expected FROM clearance_0283 WHERE relation_id=item.relation_id;
    EXECUTE format('DELETE FROM %s r USING pg_temp.clearance_0283 k WHERE k.relation_id=r.tableoid AND k.document=to_jsonb(r)',item.relation_id);
    GET DIAGNOSTICS actual=ROW_COUNT;
    IF actual<>expected THEN RAISE EXCEPTION '0283 exact clearance differs for %',item.relation_id; END IF;
  END LOOP;

  -- All referencing resolution children have gone. The native 0222
  -- preflight requires the verified identity keys to be cleared explicitly
  -- before its contact-history deletion, despite the underlying cascade.
  DELETE FROM app_private.personal_merge_contact_keys_v1 c USING clearance_0283 k
  WHERE k.relation_id=c.tableoid AND k.document=to_jsonb(c);
  GET DIAGNOSTICS actual=ROW_COUNT;
  DELETE FROM clearance_0283 WHERE relation_id='app_private.personal_merge_contact_keys_v1'::regclass;
  GET DIAGNOSTICS expected=ROW_COUNT;
  IF actual<>expected THEN RAISE EXCEPTION '0283 contact key exact clearance differs'; END IF;

  INSERT INTO app_private.account_target_delete_keys_v1
  SELECT pg_current_xact_id(),pg_backend_pid(),v.tableoid,jsonb_build_array(v.promotion_target_id,v.project_id,v.revision_number)
  FROM app_data.promotion_target_relationship_revisions v JOIN groups_0283 b ON (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id);
  DELETE FROM app_data.contact_target_links l USING links_0283 b
  WHERE (l.contact_id,l.revision_number,l.promotion_target_id)=(b.contact_id,b.revision_number,b.target_id) AND to_jsonb(l)=b.document;
  GET DIAGNOSTICS actual=ROW_COUNT;
  IF actual<>(SELECT count(*) FROM links_0283) THEN RAISE EXCEPTION '0283 bound link clearance differs'; END IF;
  DELETE FROM app_data.promotion_target_relationship_revisions v USING groups_0283 b WHERE (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id);
  DELETE FROM app_data.promotion_target_project_relationships p USING groups_0283 b WHERE (p.promotion_target_id,p.project_id)=(b.target_id,b.project_id);
  GET DIAGNOSTICS actual=ROW_COUNT;
  IF actual<>(SELECT count(*) FROM groups_0283) OR EXISTS (
    SELECT FROM app_private.account_target_delete_keys_v1 WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid())
  THEN RAISE EXCEPTION '0283 bound group clearance differs'; END IF;

  FOR item IN SELECT * FROM clear_order_0283 WHERE ordinal>16 ORDER BY ordinal LOOP
    SELECT count(*) INTO expected FROM clearance_0283 WHERE relation_id=item.relation_id;
    EXECUTE format('DELETE FROM %s r USING pg_temp.clearance_0283 k WHERE k.relation_id=r.tableoid AND k.document=to_jsonb(r)',item.relation_id);
    GET DIAGNOSTICS actual=ROW_COUNT;
    IF actual<>expected THEN RAISE EXCEPTION '0283 exact clearance differs for %',item.relation_id; END IF;
  END LOOP;
  IF EXISTS(TABLE clearance_0283) OR EXISTS (SELECT FROM generation_refs_0280 WHERE generation_id=ANY(generations))
  THEN RAISE EXCEPTION '0283 residual private or binding rows'; END IF;
  DELETE FROM links_0283;
  DELETE FROM groups_0283;
END
$candidate$;

\if :{?combined_personal_0285}
\else
DO $hook$
DECLARE original pg_proc%ROWTYPE; revised text;
  anchor constant text:=$anchor$  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0283 workspace hook changed'; END IF;
  revised:=replace(original.prosrc,anchor,'  PERFORM pg_temp.clear_confirmed_split_0283(trusted_app_user_id,workspace_ids,project_ids);'||E'\n'||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0283 workspace metadata changed'; END IF;
END
$hook$;
\endif
