-- Caller owns the transaction. Synthetic personal merge, staging and expiry only.
\if :{?supplied_scope_0280}
-- An integrating fixture supplies the real owners' personal contexts and issuers.
\else
CREATE TEMP TABLE scope_0280 AS
SELECT label,c.app_user_id,c.workspace_id,c.project_id,c.questionnaire_version_id,gen_random_uuid() AS cycle,label AS subject
FROM (VALUES ('due'),('control'),('open')) labels(label)
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0280.example.test',label) c;
\endif
CREATE TEMP TABLE merges_0280(label text,kind text,first_target uuid,second_target uuid,preview_id uuid,
  activation_request_id uuid,generation_id uuid,retained_id uuid,display_source uuid,phone_source uuid,email_source uuid);
CREATE TEMP TABLE dispatch_0280(label text,request_id uuid,results jsonb);
CREATE TEMP TABLE pending_0280(label text,kind text,source_type text,pending_fact_id uuid,generation_id uuid,request_id uuid);
CREATE TEMP TABLE targets_0280(label text,target_id uuid,kind text);
CREATE TEMP TABLE contacts_0280(label text,contact_id text,kind text);
CREATE TEMP TABLE end_manifest_0280(generation_id uuid,fact_count bigint,fact_fingerprint text,ended_at timestamptz);
CREATE TEMP TABLE activation_requests_0280(kind text PRIMARY KEY,request_id uuid);
INSERT INTO activation_requests_0280 VALUES ('person',gen_random_uuid()),('institution',gen_random_uuid());
INSERT INTO app_data.user_current_projects(app_user_id,project_id)
SELECT app_user_id,project_id FROM scope_0280
ON CONFLICT(app_user_id) DO UPDATE SET project_id=excluded.project_id;

CREATE FUNCTION pg_temp.capture_end_0280() RETURNS trigger LANGUAGE plpgsql AS $fn$
DECLARE manifest record;
BEGIN
  IF EXISTS(SELECT FROM merges_0280 WHERE generation_id=NEW.generation_id) THEN
    SELECT * INTO STRICT manifest FROM app_private.personal_target_merge_known_source_manifest_v1(NEW.generation_id);
    IF manifest.fact_count IS DISTINCT FROM NEW.fact_count OR manifest.fact_fingerprint IS DISTINCT FROM NEW.fact_fingerprint
    THEN RAISE EXCEPTION '0280 end manifest differs from actual receipt'; END IF;
    INSERT INTO end_manifest_0280 VALUES(NEW.generation_id,manifest.fact_count,manifest.fact_fingerprint,NEW.ended_at_utc);
  END IF;
  RETURN NEW;
END $fn$;
CREATE TRIGGER capture_end_0280 BEFORE INSERT ON app_private.personal_target_merge_end_events_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.capture_end_0280();

DO $seed$
DECLARE c record; issuer text; k text; first_id uuid; second_id uuid; ordinary uuid; preview uuid; generation uuid;
  activation uuid; contact text; code text; links jsonb; pending uuid; stage_request uuid; person_id uuid; institution_id uuid;
BEGIN
  FOR c IN SELECT * FROM scope_0280 ORDER BY label LOOP
    issuer:=coalesce(to_jsonb(c)->>'issuer','https://synthetic-0280.example.test');
    PERFORM app_data.select_personal_project_context(issuer,c.subject,c.project_id);
    FOR k IN SELECT kind FROM activation_requests_0280 WHERE c.label<>'open' OR kind='person' ORDER BY kind LOOP
      SELECT (target->>'target_id')::uuid INTO STRICT first_id FROM app_data.create_promotion_target(
        c.app_user_id,c.workspace_id,c.project_id,k,'0280 first '||k,'+1 312 555 0280','first-0280@example.test','0280-'||k||'-first');
      SELECT (target->>'target_id')::uuid INTO STRICT second_id FROM app_data.create_promotion_target(
        c.app_user_id,c.workspace_id,c.project_id,k,'0280 second '||k,'+1 312 555 0280','second-0280@example.test','0280-'||k||'-second');
      INSERT INTO targets_0280 VALUES(c.label,first_id,k),(c.label,second_id,k);
      SELECT preview_id INTO STRICT preview FROM app_data.preview_personal_target_pair_v1(
        issuer,c.subject,c.project_id,first_id,second_id);
      SELECT request_id INTO STRICT activation FROM activation_requests_0280 WHERE kind=k;
      generation:=app_private.activate_personal_target_merge_generation_v2(c.app_user_id,c.project_id,
        activation,preview,first_id,first_id,second_id,first_id);
      INSERT INTO merges_0280 VALUES(c.label,k,first_id,second_id,preview,activation,generation,first_id,first_id,second_id,first_id);
    END LOOP;
    IF c.label<>'open' THEN
      SELECT (target->>'target_id')::uuid INTO STRICT ordinary FROM app_data.create_promotion_target(
        c.app_user_id,c.workspace_id,c.project_id,'person','0280 ordinary',
        CASE WHEN c.label='due' THEN nullif(current_setting('fixture_0280.ordinary_target_phone',true),'') END,
        NULL,'0280-ordinary');
      INSERT INTO targets_0280 VALUES(c.label,ordinary,'person');
      SELECT first_target INTO STRICT person_id FROM merges_0280 WHERE label=c.label AND kind='person';
      SELECT first_target INTO STRICT institution_id FROM merges_0280 WHERE label=c.label AND kind='institution';
      contact:='0280-'||c.label||'-known';
      SELECT jsonb_agg(jsonb_build_object('targetId',t.target_id,'targetType',t.kind,'responseLevel',NULL,
        'followUpConsent','unknown','institutionRepresentativeConfirmed',false,'confirmStageZero',true))
      INTO links FROM (VALUES(person_id,'person'),(institution_id,'institution')) t(target_id,kind);
      SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
        'contact.submit.v1','0280-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
        'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0280 known',
        'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
        'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks',links));
      IF code<>'accepted' THEN RAISE EXCEPTION '0280 known contact rejected: %',code; END IF;
      INSERT INTO contacts_0280 VALUES(c.label,contact,'known');
      FOR k IN SELECT kind FROM merges_0280 WHERE label=c.label LOOP
        SELECT first_target INTO STRICT first_id FROM merges_0280 WHERE label=c.label AND kind=k;
        PERFORM app_data.update_promotion_target_relationship(c.app_user_id,c.workspace_id,c.project_id,first_id,
          1,1,'active','0280 known project','progress_update',NULL,'0280-project-'||k,NULL);
      END LOOP;
      PERFORM app_data.create_target_institution_relationship(c.app_user_id,c.workspace_id,c.project_id,
        person_id,institution_id,'partnership_service','0280 known cross generation','0280-cross');
    END IF;
    contact:='0280-'||c.label||'-unknown';
    SELECT result_code INTO STRICT code FROM app_data.apply_contact_submit_v3(c.app_user_id,contact||'-submit',1,
      'contact.submit.v1','0280-device',contact,0,jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,
      'projectId',c.project_id,'questionnaireVersionId',c.questionnaire_version_id,'reason','0280 unknown',
      'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC','channel','video_call',
      'location',jsonb_build_object('kind','not_applicable'),'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
    IF code<>'accepted' THEN RAISE EXCEPTION '0280 unknown contact rejected: %',code; END IF;
    INSERT INTO contacts_0280 VALUES(c.label,contact,'unknown');
    FOR k,generation IN SELECT kind,generation_id FROM merges_0280 WHERE label=c.label LOOP
      stage_request:=gen_random_uuid();
      pending:=app_private.stage_unassigned_personal_merge_contact_v1(c.app_user_id,c.workspace_id,c.project_id,
        stage_request,generation,contact,1,CASE WHEN k='person' THEN 2 ELSE NULL END,
        CASE WHEN k='person' THEN 'yes' ELSE 'not_applicable' END,k='institution',true);
      INSERT INTO pending_0280 VALUES(c.label,k,'contact',pending,generation,stage_request);
      stage_request:=gen_random_uuid();
      SELECT pending_fact_id INTO STRICT pending FROM app_private.stage_unassigned_personal_merge_project_relationship_v1(
        c.app_user_id,c.workspace_id,c.project_id,stage_request,generation,2,'paused','0280 unknown note','progress_update','0280 detail');
      INSERT INTO pending_0280 VALUES(c.label,k,'project',pending,generation,stage_request);
    END LOOP;
  END LOOP;
END $seed$;

-- Age only the two synthetic accounts' targets after all live operations.
UPDATE app_data.promotion_targets t SET created_at=clock_timestamp()-interval '14 months'
FROM targets_0280 x WHERE t.promotion_target_id=x.target_id AND x.label IN ('due','control');

\if :{?defer_dispatch_0300}
-- 0300 uses these real inputs and the manifest capture with its own dispatch.
\else
DO $dispatch$
DECLARE c record; request uuid:=gen_random_uuid(); result jsonb;
BEGIN
  FOR c IN SELECT * FROM scope_0280 WHERE label IN ('due','control') ORDER BY label LOOP
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(c.app_user_id,c.workspace_id,c.project_id,request) d;
    IF jsonb_array_length(result) IS DISTINCT FROM 3 OR EXISTS (
      SELECT FROM jsonb_array_elements(result) x WHERE x->>'outcome' IS DISTINCT FROM 'expired')
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(c.app_user_id,request) IS DISTINCT FROM true
      OR (SELECT count(*) FROM app_data.promotion_targets t JOIN targets_0280 x ON x.target_id=t.promotion_target_id
          WHERE x.label=c.label AND t.status='anonymized')<>5
    THEN RAISE EXCEPTION '0280 dispatch invalid for %: %',c.label,result; END IF;
    INSERT INTO dispatch_0280 VALUES(c.label,request,result);
  END LOOP;
END $dispatch$;
DROP TRIGGER capture_end_0280 ON app_private.personal_target_merge_end_events_v1;
DROP FUNCTION pg_temp.capture_end_0280();
\endif
