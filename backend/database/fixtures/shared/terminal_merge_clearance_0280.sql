\if :{?combined_personal_0285}
\else
DO $baseline$
DECLARE a record; saved jsonb:=(SELECT state FROM facts_before_0280);
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  IF (SELECT count(*) FROM merges_0280)<>5 OR (SELECT count(*) FROM end_manifest_0280)<>4
    OR (SELECT count(*) FROM pending_0280 WHERE label='due')<>4
    OR (SELECT count(*) FROM pending_0280 WHERE label='open')<>2
    OR EXISTS (SELECT FROM end_manifest_0280 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
      WHERE (m.fact_count,m.fact_fingerprint,m.ended_at) IS DISTINCT FROM (e.fact_count,e.fact_fingerprint,e.ended_at_utc))
    OR EXISTS (SELECT FROM merges_0280 m JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 v USING(generation_id) WHERE m.label IN ('due','control')
      AND (g.valid_source IS NOT TRUE OR v.valid_source IS NOT TRUE))
    OR EXISTS (SELECT FROM pending_0280 p JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE p.label IN ('due','control') AND t.valid_source IS NOT TRUE)
    OR (SELECT count(*) FROM dispatch_0280 d JOIN scope_0280 s USING(label)
      WHERE app_private.personal_target_expiry_dispatch_receipt_valid_v1(s.app_user_id,d.request_id))<>2
    OR NOT EXISTS (SELECT FROM end_manifest_0280 m JOIN generation_proofs_0280 g USING(generation_id)
      WHERE m.fact_fingerprint IS DISTINCT FROM g.current_fact_fingerprint)
  THEN RAISE EXCEPTION '0280 missing real terminal, manifest or pending evidence'; END IF;
  RAISE NOTICE '0280 % of four terminal manifests changed after anonymization',
    (SELECT count(*) FROM end_manifest_0280 m JOIN generation_proofs_0280 g USING(generation_id)
      WHERE m.fact_fingerprint IS DISTINCT FROM g.current_fact_fingerprint);
  FOR a IN SELECT * FROM scope_0280 WHERE label IN ('due','open') LOOP
    BEGIN
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0280 original account expiry ignored merge dependencies';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0280 original expiry rejection left partial state'; END IF;
  END LOOP;
END
$baseline$;

SAVEPOINT candidate_0280;
\endif
CREATE TEMP TABLE merge_clearance_keys_0280(relation_id oid,row_key jsonb,document jsonb NOT NULL,
  PRIMARY KEY(relation_id,row_key)) ON COMMIT DROP;
CREATE TEMP TABLE bound_links_0280(contact_id text,revision_number integer,target_id uuid,document jsonb,
  PRIMARY KEY(contact_id,revision_number,target_id)) ON COMMIT DROP;
CREATE TEMP TABLE project_groups_0280(target_id uuid,project_id uuid,PRIMARY KEY(target_id,project_id)) ON COMMIT DROP;
CREATE TEMP TABLE institution_groups_0280(relationship_id uuid PRIMARY KEY) ON COMMIT DROP;

DO $guards$
DECLARE routine regprocedure; original pg_proc%ROWTYPE; revised text; anchor constant text:=E'\nBEGIN\n';
  branch constant text:=$branch$
  IF TG_OP='DELETE' AND TG_RELID IN (
    'app_private.personal_target_expiry_dispatch_units_v1'::regclass,
    'app_private.personal_target_expiry_dispatch_requests_v1'::regclass,
    'app_private.personal_merge_unassigned_contact_purges_v1'::regclass,
    'app_private.personal_merge_unassigned_project_relationship_purges_v1'::regclass,
    'app_private.personal_merge_unassigned_contact_requests_v1'::regclass,
    'app_private.personal_merge_unassigned_project_relationship_requests_v1'::regclass,
    'app_private.personal_target_pair_preview_audit_events'::regclass,
    'app_private.personal_target_merge_activation_audit_v1'::regclass,
    'app_private.personal_target_merge_activation_requests_v1'::regclass,
    'app_private.personal_target_merge_end_events_v1'::regclass,
    'app_private.personal_target_merge_generation_members_v1'::regclass,
    'app_private.personal_target_merge_generations_v1'::regclass
  ) THEN
    DELETE FROM pg_temp.merge_clearance_keys_0280 k
    WHERE k.relation_id=TG_RELID AND k.document=to_jsonb(OLD);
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
    THEN RAISE EXCEPTION '0280 immutable guard drift: %',routine; END IF;
    revised:=replace(original.prosrc,anchor,anchor||branch);
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
    IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=routine AND p.prosrc=revised
      AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0280 guard metadata drift'; END IF;
  END LOOP;
END
$guards$;

CREATE FUNCTION pg_temp.clear_terminal_merge_0280(actor uuid,workspaces uuid[],projects uuid[])
RETURNS void LANGUAGE plpgsql AS $clear$
DECLARE targets uuid[]; generations uuid[]; dispatches uuid[]; artifact regclass; expected bigint; actual bigint;
BEGIN
  targets:=ARRAY(SELECT t.promotion_target_id FROM app_data.promotion_targets t WHERE t.workspace_id=ANY(workspaces));
  generations:=ARRAY(SELECT DISTINCT r.generation_id FROM generation_refs_0280 r
    WHERE r.generation_id IS NOT NULL AND (r.actor_id=actor OR r.workspace_id=ANY(workspaces)
      OR r.project_id=ANY(projects) OR r.target_id=ANY(targets)));

  IF EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 m
    WHERE m.generation_id=ANY(generations) OR m.workspace_id=ANY(workspaces) OR m.promotion_target_id=ANY(targets))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0280 open merge generation requires an expiry policy'; END IF;

  IF cardinality(generations)<>(SELECT count(*) FROM app_private.personal_target_merge_generations_v1 WHERE generation_id=ANY(generations))
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.generation_id=ANY(generations)
      AND ((r.actor_id IS NOT NULL AND r.actor_id<>actor) OR (r.workspace_id IS NOT NULL AND NOT r.workspace_id=ANY(workspaces))
        OR (r.project_id IS NOT NULL AND NOT r.project_id=ANY(projects)) OR (r.target_id IS NOT NULL AND NOT r.target_id=ANY(targets))
        OR r.role IN ('contact_confirmation','contact_resolution','project_resolution','project_entry_resolution','mixed_resolution','mixed_entry_resolution')))
    OR EXISTS (SELECT FROM generation_proofs_0280 g WHERE g.generation_id=ANY(generations)
      AND (g.created_by_app_user_id<>actor OR NOT g.workspace_id=ANY(workspaces) OR g.valid_source IS NOT TRUE))
    OR EXISTS (SELECT FROM activation_proofs_0280 a WHERE a.generation_id=ANY(generations) AND a.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM terminal_pending_0280 p WHERE p.generation_id=ANY(generations) AND p.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM app_private.personal_merge_unassigned_contact_purges_v1 q
      WHERE q.generation_id=ANY(generations) AND NOT EXISTS (
        SELECT FROM app_private.personal_merge_unassigned_contact_requests_v1 p WHERE (p.pending_fact_id,p.generation_id)=(q.pending_fact_id,q.generation_id)))
    OR EXISTS (SELECT FROM app_private.personal_merge_unassigned_project_relationship_purges_v1 q
      WHERE q.generation_id=ANY(generations) AND NOT EXISTS (
        SELECT FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 p WHERE (p.pending_fact_id,p.generation_id)=(q.pending_fact_id,q.generation_id)))
    OR EXISTS (SELECT FROM app_data.promotion_targets t WHERE t.promotion_target_id=ANY(targets) AND t.created_by_app_user_id<>actor)
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN app_data.contacts c USING(contact_id)
      WHERE c.workspace_id=ANY(workspaces))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0280 inconsistent terminal merge source'; END IF;

  -- Request IDs are actor-scoped. Select both ends of every dispatch unit,
  -- then validate the exact existing parent/child receipt contract.
  IF EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 u
    LEFT JOIN app_private.personal_target_expiry_dispatch_requests_v1 r USING(actor_app_user_id,request_id)
    WHERE (u.actor_app_user_id=actor OR u.generation_id=ANY(generations) OR u.promotion_target_id=ANY(targets)
      OR r.workspace_id=ANY(workspaces) OR r.project_id=ANY(projects))
      AND (u.actor_app_user_id<>actor OR r.request_id IS NULL OR NOT r.workspace_id=ANY(workspaces) OR NOT r.project_id=ANY(projects)
        OR u.outcome<>'expired' OR (u.generation_id IS NOT NULL AND NOT u.generation_id=ANY(generations))
        OR (u.promotion_target_id IS NOT NULL AND NOT u.promotion_target_id=ANY(targets))))
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 r
      WHERE (r.actor_app_user_id=actor OR r.workspace_id=ANY(workspaces) OR r.project_id=ANY(projects))
      AND (r.actor_app_user_id<>actor OR NOT r.workspace_id=ANY(workspaces) OR NOT r.project_id=ANY(projects)
        OR r.unit_count<>r.expired_count OR NOT app_private.personal_target_expiry_dispatch_receipt_valid_v1(r.actor_app_user_id,r.request_id)))
    OR EXISTS (SELECT FROM generation_proofs_0280 g WHERE g.generation_id=ANY(generations) AND NOT EXISTS (
      SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 u
      JOIN app_private.personal_target_expiry_dispatch_requests_v1 r USING(actor_app_user_id,request_id)
      WHERE u.actor_app_user_id=actor AND u.generation_id=g.generation_id AND u.child_request_id=g.end_request
        AND r.workspace_id=g.workspace_id AND r.project_id=g.end_project AND u.processed_at_utc=g.ended_at_utc))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0280 inconsistent dispatch source'; END IF;
  dispatches:=ARRAY(SELECT request_id FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=actor AND workspace_id=ANY(workspaces));

  IF EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts p
    WHERE (p.actor_app_user_id=actor OR p.workspace_id=ANY(workspaces)
      OR p.first_target_id=ANY(targets) OR p.second_target_id=ANY(targets))
      AND (p.actor_app_user_id<>actor OR NOT p.workspace_id=ANY(workspaces) OR NOT EXISTS (
        SELECT FROM activation_proofs_0280 a WHERE a.preview_id=p.preview_id AND a.generation_id=ANY(generations) AND a.valid_source)))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_activation_audit_v1 e
      WHERE (e.actor_app_user_id=actor OR e.workspace_id=ANY(workspaces)) AND NOT EXISTS (
        SELECT FROM app_private.personal_target_merge_activation_requests_v1 a WHERE a.actor_app_user_id=e.actor_app_user_id
          AND a.request_id=e.request_id AND a.workspace_id=e.workspace_id AND a.generation_id=ANY(generations)))
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events e
      WHERE (e.actor_app_user_id=actor OR e.workspace_id=ANY(workspaces))
        AND (e.actor_app_user_id<>actor OR NOT e.workspace_id=ANY(workspaces)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0280 inconsistent or unconsumed pair or activation source'; END IF;

  -- Bindings are not erased by NULLing the original generation columns.
  -- In a personal root being cleared, select complete dependent facts and
  -- prove their original endpoints before deleting anything.
  INSERT INTO bound_links_0280
  SELECT contact_id,revision_number,promotion_target_id,to_jsonb(l)
  FROM app_data.contact_target_links l WHERE l.merge_generation_id=ANY(generations);
  INSERT INTO project_groups_0280
  SELECT promotion_target_id,project_id FROM app_data.promotion_target_project_relationships WHERE merge_generation_id=ANY(generations)
  UNION SELECT promotion_target_id,project_id FROM app_data.promotion_target_relationship_revisions WHERE merge_generation_id=ANY(generations);
  INSERT INTO institution_groups_0280
  SELECT relationship_id FROM app_data.promotion_target_institution_relationships
    WHERE person_merge_generation_id=ANY(generations) OR institution_merge_generation_id=ANY(generations)
  UNION SELECT relationship_id FROM app_data.promotion_target_institution_relation_revisions
    WHERE person_merge_generation_id=ANY(generations) OR institution_merge_generation_id=ANY(generations);

  IF EXISTS (SELECT FROM bound_links_0280 b
    JOIN app_data.contact_target_links l ON (l.contact_id,l.revision_number,l.promotion_target_id)=(b.contact_id,b.revision_number,b.target_id)
    LEFT JOIN app_data.contacts c ON c.contact_id=l.contact_id LEFT JOIN app_data.projects p ON p.project_id=c.project_id
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(l.contact_id,l.revision_number)
    LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=l.promotion_target_id
    WHERE ((c.app_user_id,c.workspace_id)=(actor,t.workspace_id) AND c.workspace_id=ANY(workspaces) AND c.project_id=ANY(projects)
      AND p.workspace_id=c.workspace_id AND t.created_by_app_user_id=actor AND v.revised_by_app_user_id=actor
      AND pg_temp.bound_member_0280(l.merge_generation_id,l.promotion_target_id,c.workspace_id,generations)
      AND (SELECT count(*)=1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v.snapshot->'targetLinks')='array'
        THEN v.snapshot->'targetLinks' ELSE '[]'::jsonb END) link
        WHERE link->>'targetId'=l.promotion_target_id::text)
      AND (SELECT count(*)=1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(v.snapshot->'targetLinks')='array'
        THEN v.snapshot->'targetLinks' ELSE '[]'::jsonb END) link
        WHERE link @> jsonb_build_object('targetId',l.promotion_target_id,'targetType',t.target_type,
          'responseLevel',l.response_level,'followUpConsent',l.follow_up_consent,
          'institutionRepresentativeConfirmed',l.institution_representative_confirmed,'confirmStageZero',l.confirmed_project_entry))
      ) IS NOT TRUE)
    OR EXISTS (SELECT FROM project_groups_0280 b
      LEFT JOIN app_data.promotion_target_project_relationships p ON (p.promotion_target_id,p.project_id)=(b.target_id,b.project_id)
      LEFT JOIN app_data.projects j ON j.project_id=b.project_id LEFT JOIN app_data.promotion_targets t ON t.promotion_target_id=b.target_id
      LEFT JOIN app_data.promotion_target_relationship_revisions first ON (first.promotion_target_id,first.project_id,first.revision_number)=(b.target_id,b.project_id,1)
      LEFT JOIN app_data.promotion_target_relationship_revisions last ON (last.promotion_target_id,last.project_id,last.revision_number)=(b.target_id,b.project_id,p.current_revision)
      WHERE (t.workspace_id=ANY(workspaces) AND j.workspace_id=t.workspace_id AND b.project_id=ANY(projects)
        AND t.created_by_app_user_id=actor AND p.established_by_app_user_id=actor AND p.updated_by_app_user_id=actor
        AND first.changed_by_app_user_id=actor AND last.changed_by_app_user_id=actor
        AND p.current_stage=last.new_stage AND p.current_lifecycle_status='ended' AND last.new_lifecycle_status='ended'
        AND p.current_follow_up_note IS NULL AND last.follow_up_note IS NULL
        AND pg_temp.bound_member_0280(p.merge_generation_id,p.promotion_target_id,t.workspace_id,generations)) IS NOT TRUE)
    OR EXISTS (SELECT FROM project_groups_0280 b JOIN app_data.promotion_target_relationship_revisions v
      ON (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id) JOIN app_data.promotion_targets t USING(promotion_target_id)
      WHERE (v.changed_by_app_user_id=actor AND v.resolved_conflict_id IS NULL AND v.follow_up_note IS NULL
        AND v.reason_detail IS NULL AND v.requested_follow_up_note IS NULL
        AND pg_temp.bound_member_0280(v.merge_generation_id,v.promotion_target_id,t.workspace_id,generations)) IS NOT TRUE)
    OR EXISTS (SELECT FROM project_groups_0280 b JOIN app_data.promotion_target_relationship_conflicts c
      ON (c.promotion_target_id,c.project_id)=(b.target_id,b.project_id))
    OR EXISTS (SELECT FROM institution_groups_0280 b LEFT JOIN app_data.promotion_target_institution_relationships p USING(relationship_id)
      LEFT JOIN app_data.promotion_targets person ON person.promotion_target_id=p.person_target_id
      LEFT JOIN app_data.promotion_targets institution ON institution.promotion_target_id=p.institution_target_id
      LEFT JOIN app_data.promotion_target_institution_relation_revisions first ON (first.relationship_id,first.revision_number)=(b.relationship_id,1)
      LEFT JOIN app_data.promotion_target_institution_relation_revisions last ON (last.relationship_id,last.revision_number)=(b.relationship_id,p.current_revision)
      WHERE (p.workspace_id=ANY(workspaces) AND person.workspace_id=p.workspace_id AND institution.workspace_id=p.workspace_id
        AND person.target_type='person' AND institution.target_type='institution'
        AND person.created_by_app_user_id=actor AND institution.created_by_app_user_id=actor
        AND p.created_by_app_user_id=actor AND p.updated_by_app_user_id=actor
        AND first.changed_by_app_user_id=actor AND last.changed_by_app_user_id=actor
        AND p.ended_at IS NOT NULL AND last.ended_at=p.ended_at AND last.new_status='ended'
        AND (p.role_description IS NULL OR p.role_description='[已匿名化]')
        AND pg_temp.bound_member_0280(p.person_merge_generation_id,p.person_target_id,p.workspace_id,generations)
        AND pg_temp.bound_member_0280(p.institution_merge_generation_id,p.institution_target_id,p.workspace_id,generations)) IS NOT TRUE)
    OR EXISTS (SELECT FROM institution_groups_0280 b JOIN app_data.promotion_target_institution_relation_revisions v USING(relationship_id)
      JOIN app_data.promotion_target_institution_relationships p USING(relationship_id)
      WHERE (v.changed_by_app_user_id=actor
        AND pg_temp.bound_member_0280(v.person_merge_generation_id,p.person_target_id,p.workspace_id,generations)
        AND pg_temp.bound_member_0280(v.institution_merge_generation_id,p.institution_target_id,p.workspace_id,generations)) IS NOT TRUE)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0280 inconsistent bound personal facts'; END IF;

  -- Existing 0224 guards already consume exact business-row DELETE keys.
  -- Use that contract for all revisions in each verified projection group.
  INSERT INTO app_private.account_target_delete_keys_v1
  SELECT pg_current_xact_id(),pg_backend_pid(),v.tableoid,jsonb_build_array(v.promotion_target_id,v.project_id,v.revision_number)
  FROM app_data.promotion_target_relationship_revisions v JOIN project_groups_0280 b
    ON (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id)
  UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),v.tableoid,jsonb_build_array(v.relationship_id,v.revision_number)
  FROM app_data.promotion_target_institution_relation_revisions v JOIN institution_groups_0280 b USING(relationship_id)
  UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),p.tableoid,jsonb_build_array(p.relationship_id)
  FROM app_data.promotion_target_institution_relationships p JOIN institution_groups_0280 b USING(relationship_id);

  DELETE FROM app_data.contact_target_links l USING bound_links_0280 b
  WHERE (l.contact_id,l.revision_number,l.promotion_target_id)=(b.contact_id,b.revision_number,b.target_id) AND to_jsonb(l)=b.document;
  GET DIAGNOSTICS actual=ROW_COUNT;
  IF actual<>(SELECT count(*) FROM bound_links_0280) THEN RAISE EXCEPTION '0280 bound links changed during clearance'; END IF;
  DELETE FROM app_data.promotion_target_institution_relation_revisions v USING institution_groups_0280 b WHERE v.relationship_id=b.relationship_id;
  DELETE FROM app_data.promotion_target_institution_relationships p USING institution_groups_0280 b WHERE p.relationship_id=b.relationship_id;
  DELETE FROM app_data.promotion_target_relationship_revisions v USING project_groups_0280 b
  WHERE (v.promotion_target_id,v.project_id)=(b.target_id,b.project_id);
  DELETE FROM app_data.promotion_target_project_relationships p USING project_groups_0280 b
  WHERE (p.promotion_target_id,p.project_id)=(b.target_id,b.project_id);
  GET DIAGNOSTICS actual=ROW_COUNT;
  IF actual<>(SELECT count(*) FROM project_groups_0280) OR EXISTS (
    SELECT FROM app_private.account_target_delete_keys_v1 WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid())
  THEN RAISE EXCEPTION '0280 incomplete bound relationship clearance'; END IF;

  -- Exact row proofs for the verified private receipt chain. All business
  -- rows outside the bound groups continue through the actual 0222–0224.
  INSERT INTO merge_clearance_keys_0280
  SELECT u.tableoid,jsonb_build_array(u.actor_app_user_id,u.request_id,u.unit_ordinal),to_jsonb(u)
    FROM app_private.personal_target_expiry_dispatch_units_v1 u WHERE u.actor_app_user_id=actor AND u.request_id=ANY(dispatches)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.actor_app_user_id,r.request_id),to_jsonb(r)
    FROM app_private.personal_target_expiry_dispatch_requests_v1 r WHERE r.actor_app_user_id=actor AND r.request_id=ANY(dispatches)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.pending_fact_id),to_jsonb(r)
    FROM app_private.personal_merge_unassigned_contact_purges_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.pending_fact_id),to_jsonb(r)
    FROM app_private.personal_merge_unassigned_project_relationship_purges_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.pending_fact_id),to_jsonb(r)
    FROM app_private.personal_merge_unassigned_contact_requests_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.pending_fact_id),to_jsonb(r)
    FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT p.tableoid,jsonb_build_array(p.preview_id),to_jsonb(p)
    FROM app_private.personal_target_pair_preview_receipts p JOIN app_private.personal_target_merge_activation_requests_v1 a USING(preview_id)
    WHERE a.generation_id=ANY(generations)
  UNION ALL SELECT e.tableoid,jsonb_build_array(e.audit_event_id),to_jsonb(e)
    FROM app_private.personal_target_pair_preview_audit_events e WHERE e.actor_app_user_id=actor AND e.workspace_id=ANY(workspaces)
  UNION ALL SELECT e.tableoid,jsonb_build_array(e.audit_event_id),to_jsonb(e)
    FROM app_private.personal_target_merge_activation_audit_v1 e JOIN app_private.personal_target_merge_activation_requests_v1 a USING(actor_app_user_id,request_id)
    WHERE a.generation_id=ANY(generations)
  UNION ALL SELECT a.tableoid,jsonb_build_array(a.actor_app_user_id,a.request_id),to_jsonb(a)
    FROM app_private.personal_target_merge_activation_requests_v1 a WHERE a.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.generation_id),to_jsonb(r)
    FROM app_private.personal_target_merge_end_events_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.generation_id,r.promotion_target_id),to_jsonb(r)
    FROM app_private.personal_target_merge_generation_members_v1 r WHERE r.generation_id=ANY(generations)
  UNION ALL SELECT r.tableoid,jsonb_build_array(r.generation_id),to_jsonb(r)
    FROM app_private.personal_target_merge_generations_v1 r WHERE r.generation_id=ANY(generations);

  DELETE FROM app_private.personal_target_pair_preview_receipts t USING merge_clearance_keys_0280 k
  WHERE k.relation_id=t.tableoid AND k.document=to_jsonb(t);
  GET DIAGNOSTICS actual=ROW_COUNT;
  DELETE FROM merge_clearance_keys_0280 WHERE relation_id='app_private.personal_target_pair_preview_receipts'::regclass;
  GET DIAGNOSTICS expected=ROW_COUNT;
  IF actual<>expected THEN RAISE EXCEPTION '0280 incomplete consumed preview clearance'; END IF;

  FOREACH artifact IN ARRAY ARRAY[
    'app_private.personal_target_expiry_dispatch_units_v1'::regclass,
    'app_private.personal_target_expiry_dispatch_requests_v1'::regclass,
    'app_private.personal_merge_unassigned_contact_purges_v1'::regclass,
    'app_private.personal_merge_unassigned_project_relationship_purges_v1'::regclass,
    'app_private.personal_merge_unassigned_contact_requests_v1'::regclass,
    'app_private.personal_merge_unassigned_project_relationship_requests_v1'::regclass,
    'app_private.personal_target_pair_preview_audit_events'::regclass,
    'app_private.personal_target_merge_activation_audit_v1'::regclass,
    'app_private.personal_target_merge_activation_requests_v1'::regclass,
    'app_private.personal_target_merge_end_events_v1'::regclass,
    'app_private.personal_target_merge_generation_members_v1'::regclass,
    'app_private.personal_target_merge_generations_v1'::regclass
  ] LOOP
    SELECT count(*) INTO expected FROM merge_clearance_keys_0280 WHERE relation_id=artifact;
    EXECUTE format('DELETE FROM %s t USING pg_temp.merge_clearance_keys_0280 k WHERE k.relation_id=t.tableoid AND k.document=to_jsonb(t)',artifact);
    GET DIAGNOSTICS actual=ROW_COUNT;
    IF actual<>expected THEN RAISE EXCEPTION '0280 incomplete private clearance of %',artifact; END IF;
  END LOOP;
  IF EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS (SELECT FROM generation_refs_0280 WHERE generation_id=ANY(generations))
  THEN RAISE EXCEPTION '0280 residual merge key or generation reference'; END IF;
  DELETE FROM bound_links_0280;
  DELETE FROM project_groups_0280;
  DELETE FROM institution_groups_0280;
END
$clear$;

\if :{?combined_personal_0285}
\else
-- Existing 0227 lock order, workspace and project locks, and 0224 merge
-- fence (NOWAIT) are acquired before the temporary candidate is called.
DO $hook$
DECLARE original pg_proc%ROWTYPE; revised text;
  anchor constant text:=$anchor$  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0280 workspace hook drift'; END IF;
  revised:=replace(original.prosrc,anchor,'  PERFORM pg_temp.clear_terminal_merge_0280(trusted_app_user_id,workspace_ids,project_ids);'||E'\n'||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0280 workspace metadata drift'; END IF;
END
$hook$;
\endif
