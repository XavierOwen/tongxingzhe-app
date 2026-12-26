-- Use the unchanged native 0280 inputs and delay just the first dispatch.
\set defer_dispatch_0300 true
\ir terminal_merge_seed_0280.sql
\unset defer_dispatch_0300

CREATE TEMP TABLE dispatch_evidence_0300(
  label text,phase text,request_id uuid,result jsonb,parent_row jsonb,units jsonb,PRIMARY KEY(label,phase));

-- Suppress only one real purge receipt, as in 0131. The native generation
-- writer must then throw and restore its unit while other units continue.
CREATE FUNCTION pg_temp.suppress_partial_pending_0300() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF EXISTS (SELECT FROM pending_0280 p WHERE p.label='due' AND p.kind='institution'
    AND p.source_type='contact' AND p.pending_fact_id=NEW.pending_fact_id)
  THEN RETURN NULL; END IF;
  RETURN NEW;
END
$fault$;
CREATE TRIGGER suppress_partial_pending_0300 BEFORE INSERT ON app_private.personal_merge_unassigned_contact_purges_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.suppress_partial_pending_0300();

-- The successful generation runs before ordinary targets. Move only the
-- already selected synthetic ordinary target's due clock, as in 0131.
CREATE FUNCTION pg_temp.drift_partial_due_0300() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NEW.status='anonymized' AND OLD.status='active' AND EXISTS (SELECT FROM merges_0280 m
    WHERE m.label='due' AND m.kind='person' AND m.first_target=NEW.promotion_target_id) THEN
    UPDATE app_data.promotion_targets SET created_at=clock_timestamp()
    WHERE promotion_target_id=(SELECT t.target_id FROM targets_0280 t WHERE t.label='due'
      AND NOT EXISTS (SELECT FROM merges_0280 m WHERE m.label=t.label AND t.target_id IN (m.first_target,m.second_target)));
    IF NOT FOUND THEN RAISE EXCEPTION '0300 missing selected ordinary target'; END IF;
  END IF;
  RETURN NEW;
END
$fault$;
CREATE TRIGGER drift_partial_due_0300 BEFORE UPDATE ON app_data.promotion_targets
FOR EACH ROW EXECUTE FUNCTION pg_temp.drift_partial_due_0300();

DO $dispatch$
DECLARE c record; request uuid:=gen_random_uuid(); result jsonb; failed uuid; succeeded uuid; skipped uuid;
  targets_before jsonb; targets_after jsonb; pending_before jsonb; pending_after jsonb;
BEGIN
  SELECT generation_id INTO STRICT failed FROM merges_0280 WHERE label='due' AND kind='institution';
  SELECT generation_id INTO STRICT succeeded FROM merges_0280 WHERE label='due' AND kind='person';
  SELECT t.target_id INTO STRICT skipped FROM targets_0280 t WHERE t.label='due'
    AND NOT EXISTS (SELECT FROM merges_0280 m WHERE m.label=t.label AND t.target_id IN (m.first_target,m.second_target));
  SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid,t.xmin::text,to_jsonb(a),a.ctid,a.xmin::text)
    ORDER BY t.promotion_target_id,a.assignment_id) INTO targets_before
  FROM app_data.promotion_targets t JOIN app_data.promotion_target_assignments a USING(promotion_target_id)
  JOIN app_private.personal_target_merge_generation_members_v1 m USING(promotion_target_id) WHERE m.generation_id=failed;
  SELECT jsonb_agg(document ORDER BY kind) INTO pending_before FROM (
    SELECT 'contact' AS kind,jsonb_build_array(to_jsonb(f),f.ctid,f.xmin::text) AS document
      FROM app_data.personal_merge_unassigned_contact_facts_v1 f JOIN pending_0280 p USING(pending_fact_id)
      WHERE p.generation_id=failed
    UNION ALL
    SELECT 'project',jsonb_build_array(to_jsonb(f),f.ctid,f.xmin::text)
      FROM app_data.personal_merge_unassigned_project_relationship_facts_v1 f JOIN pending_0280 p USING(pending_fact_id)
      WHERE p.generation_id=failed
  ) payloads;

  FOR c IN SELECT * FROM scope_0280 WHERE label IN ('due','control') ORDER BY label LOOP
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,request) d;
    IF jsonb_array_length(result) IS DISTINCT FROM 3
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,request) IS NOT TRUE
      OR (c.label='due' AND (
        NOT result @> jsonb_build_array(jsonb_build_object('unit_kind','generation','unit_id',succeeded,'outcome','expired'))
        OR NOT result @> jsonb_build_array(jsonb_build_object('unit_kind','generation','unit_id',failed,'outcome','failed',
          'failure_code','integrity_failure','failure_sqlstate','55000','processed_at_utc',NULL::text))
        OR NOT result @> jsonb_build_array(jsonb_build_object('unit_kind','target','unit_id',skipped,'outcome','skipped',
          'failure_code','not_due','failure_sqlstate',NULL::text,'processed_at_utc',NULL::text))))
      OR (c.label='control' AND EXISTS (SELECT FROM jsonb_array_elements(result) u WHERE u->>'outcome'<>'expired'))
    THEN RAISE EXCEPTION '0300 native mixed/control dispatch differs for %: %',c.label,result; END IF;
    INSERT INTO dispatch_0280 VALUES(c.label,request,result);
    INSERT INTO dispatch_evidence_0300
    SELECT c.label,'initial',request,result,jsonb_build_array(to_jsonb(r),r.ctid,r.xmin::text),
      (SELECT jsonb_agg(jsonb_build_array(to_jsonb(u),u.ctid,u.xmin::text) ORDER BY u.unit_ordinal)
        FROM app_private.personal_target_expiry_dispatch_units_v1 u WHERE (u.actor_app_user_id,u.request_id)=(c.app_user_id,request))
    FROM app_private.personal_target_expiry_dispatch_requests_v1 r WHERE (r.actor_app_user_id,r.request_id)=(c.app_user_id,request);
  END LOOP;

  SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid,t.xmin::text,to_jsonb(a),a.ctid,a.xmin::text)
    ORDER BY t.promotion_target_id,a.assignment_id) INTO targets_after
  FROM app_data.promotion_targets t JOIN app_data.promotion_target_assignments a USING(promotion_target_id)
  JOIN app_private.personal_target_merge_generation_members_v1 m USING(promotion_target_id) WHERE m.generation_id=failed;
  SELECT jsonb_agg(document ORDER BY kind) INTO pending_after FROM (
    SELECT 'contact' AS kind,jsonb_build_array(to_jsonb(f),f.ctid,f.xmin::text) AS document
      FROM app_data.personal_merge_unassigned_contact_facts_v1 f JOIN pending_0280 p USING(pending_fact_id)
      WHERE p.generation_id=failed
    UNION ALL
    SELECT 'project',jsonb_build_array(to_jsonb(f),f.ctid,f.xmin::text)
      FROM app_data.personal_merge_unassigned_project_relationship_facts_v1 f JOIN pending_0280 p USING(pending_fact_id)
      WHERE p.generation_id=failed
  ) payloads;
  IF jsonb_array_length(targets_before) IS DISTINCT FROM 2 OR jsonb_array_length(pending_before) IS DISTINCT FROM 2
    OR targets_before IS DISTINCT FROM targets_after OR pending_before IS DISTINCT FROM pending_after
    OR (SELECT count(*) FROM app_private.personal_target_merge_active_members_v1 WHERE generation_id=failed)<>2
    OR EXISTS (SELECT FROM app_private.personal_target_merge_end_events_v1 WHERE generation_id=failed)
    OR EXISTS (SELECT FROM app_data.promotion_target_retention_events r WHERE r.promotion_target_id=skipped
      OR r.promotion_target_id IN (SELECT promotion_target_id FROM app_private.personal_target_merge_generation_members_v1 WHERE generation_id=failed))
    OR NOT EXISTS (SELECT FROM app_data.promotion_targets WHERE promotion_target_id=skipped AND status='active')
    OR (SELECT count(*) FROM end_manifest_0280 WHERE fact_count>0)<>3
    OR (SELECT count(*) FROM dispatch_evidence_0300)<>2
  THEN RAISE EXCEPTION '0300 failed unit did not restore its targets, original assignments and pending payloads'; END IF;
END
$dispatch$;

DROP TRIGGER suppress_partial_pending_0300 ON app_private.personal_merge_unassigned_contact_purges_v1;
DROP TRIGGER drift_partial_due_0300 ON app_data.promotion_targets;
DROP TRIGGER capture_end_0280 ON app_private.personal_target_merge_end_events_v1;
DROP FUNCTION pg_temp.suppress_partial_pending_0300();
DROP FUNCTION pg_temp.drift_partial_due_0300();
DROP FUNCTION pg_temp.capture_end_0280();
