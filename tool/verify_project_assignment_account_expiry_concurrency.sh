#!/usr/bin/env bash

set -euo pipefail
: "${DATABASE_URL:?请设置 synthetic PostgreSQL DATABASE_URL}"
psql_command="${PSQL_COMMAND:-psql}"
export PGOPTIONS="${PGOPTIONS:-} -c timezone=UTC -c statement_timeout=120000 -c lock_timeout=30000"
psql_base=("$psql_command" "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 --set=VERBOSITY=verbose)
run_psql() { "${psql_base[@]}" --quiet --tuples-only --no-align --field-separator='|' "$@"; }
query() { run_psql --command="$1"; }
temporary_directory="$(mktemp -d)"
run_token="$(date -u +%Y%m%d%H%M%S)-$$"
holder_pid=''; waiter_pid=''; holder_app=''; waiter_app=''
cleanup() {
  local pid
  exec 3>&- 2>/dev/null || true
  for pid in "$holder_pid" "$waiter_pid"; do
    [[ -n "$pid" ]] || continue
    if kill -0 "$pid" >/dev/null 2>&1; then kill "$pid" >/dev/null 2>&1 || true; fi
    wait "$pid" >/dev/null 2>&1 || true
  done
  if [[ -n "$holder_app" || -n "$waiter_app" ]]; then
    query "SELECT pg_terminate_backend(pid) FROM pg_stat_activity
      WHERE datname=current_database() AND application_name<>''
        AND application_name IN('$holder_app','$waiter_app') AND pid<>pg_backend_pid();" >/dev/null 2>&1 || true
  fi
  rm -f "$temporary_directory/holder.fifo" "$temporary_directory/holder.out" "$temporary_directory/waiter.out"
  rmdir "$temporary_directory"
}
trap cleanup EXIT
assert_true() {
  local actual
  actual="$(query "$2")"
  [[ "$actual" == t ]] || { echo "0096/0227 $1 invariant failed: $actual" >&2; exit 1; }
}
new_uuid() { query 'SELECT gen_random_uuid();'; }
# Hash values and row versions (including value-preserving physical updates) in every application table.
state_query="$(query "SELECT 'SELECT ''STATE:''||md5(jsonb_object_agg(table_name,rows)::text) FROM ('||string_agg(format(
  'SELECT %L AS table_name,coalesce(jsonb_agg(jsonb_build_array(to_jsonb(t),t.tableoid::text,t.ctid::text,t.xmin::text) ORDER BY to_jsonb(t)::text,t.tableoid,t.ctid),''[]''::jsonb) AS rows FROM %I.%I t',
  schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)||') state;'
  FROM pg_catalog.pg_tables WHERE schemaname IN('app_data','app_private');")"
claim_query="SELECT 'CLAIMS:'||md5(jsonb_build_array(
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY request_id) FROM app_private.organization_project_membership_assignment_request_claims c),
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY request_id) FROM app_private.organization_project_membership_assignment_audit_events a),
  (SELECT jsonb_agg(to_jsonb(t) ORDER BY claim_family,request_id) FROM app_private.organization_project_membership_assignment_request_tombstones t))::text);"
issuer='https://assignment-expiry-concurrency.example.test'
bootstrap() { query "SELECT app_user_id FROM app_data.bootstrap_personal_context('$issuer','$1');"; }
owner_subject="owner-$run_token"
owner="$(bootstrap "$owner_subject")"
other="$(bootstrap "other-$run_token")"
create_org() { query "SELECT organization_workspace_id FROM app_private.create_organization_v1('$owner',gen_random_uuid(),'assignment expiry $1 $run_token');"; }
create_member() {
  local invitation
  invitation="$(query "SELECT invitation_id FROM app_private.create_organization_directed_account_invitation_v1('$owner',gen_random_uuid(),'$1','$2');")"
  query "SELECT organization_membership_id FROM app_private.accept_organization_directed_account_invitation_v1('$2','$invitation');"
}
create_project() {
  local id
  id="$(new_uuid)"
  query "INSERT INTO app_data.projects(project_id,workspace_id,display_name) VALUES('$id','$1','assignment expiry $2');" >/dev/null
  echo "$id"
}
assignment_sql() { printf "SELECT * FROM app_data.assign_organization_project_member_for_identity_v1('%s','%s','%s','%s','%s','%s');" "$issuer" "$owner_subject" "$1" "$2" "$3" "$4"; }
new_case() {
  actor="$(bootstrap "$1-$run_token")"
  cycle="$(new_uuid)"; new_request="$(new_uuid)"; old_request="$(new_uuid)"
  organization="$(create_org "$1")"
  parent="$(create_member "$organization" "$actor")"
  other_parent="$(create_member "$organization" "$other")"
  old_project="$(create_project "$organization" old)"
  new_project="$(create_project "$organization" new)"
  other_request="$(new_uuid)"
  old_sql="$(assignment_sql "$old_request" "$organization" "$old_project" "$parent")"
  new_sql="$(assignment_sql "$new_request" "$organization" "$new_project" "$parent")"
  old_receipt="$(query "$old_sql")"
  query "$(assignment_sql "$other_request" "$organization" "$new_project" "$other_parent")" >/dev/null
  parent_start="$(query "SELECT active_from_utc FROM app_data.organization_memberships WHERE organization_membership_id='$parent';")"
  expire_sql="SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1('$actor','$cycle');"
  # Only move the disposable test deadline. Both the current cycle and original request must match.
  pending_sql="SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');
    SET LOCAL session_replication_role=replica;
    UPDATE app_private.account_deletion_current SET effective_at_utc=boundary.at-interval '720 hours',purge_after_utc=boundary.at
      FROM(SELECT clock_timestamp()-interval '1 second' AS at) boundary WHERE app_user_id='$actor';
    UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=attempt.effective_at_utc,purge_after_utc=attempt.purge_after_utc
      FROM app_private.account_deletion_current attempt WHERE claim.request_id=attempt.deletion_request_id AND attempt.app_user_id='$actor';
    SET LOCAL session_replication_role=origin;"
  # Other users in the same organization and in an independent organization are unchanged.
  control_query="SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(u) ORDER BY app_user_id) FROM app_data.app_users u WHERE app_user_id IN('$owner','$other')),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY external_identity_id) FROM app_data.external_identities i WHERE app_user_id IN('$owner','$other')),
    (SELECT jsonb_agg(to_jsonb(w) ORDER BY workspace_id) FROM app_data.workspaces w WHERE workspace_id IN('$organization','$control_org') OR personal_owner_app_user_id IN('$owner','$other')),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY project_id) FROM app_data.projects p WHERE workspace_id IN('$organization','$control_org')),
    (SELECT jsonb_agg(to_jsonb(m) ORDER BY organization_membership_id) FROM app_data.organization_memberships m WHERE organization_workspace_id IN('$organization','$control_org') AND app_user_id<>'$actor'),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY project_membership_id) FROM app_data.project_memberships p JOIN app_data.organization_memberships m USING(organization_membership_id) WHERE m.organization_workspace_id IN('$organization','$control_org') AND m.app_user_id<>'$actor'),
    (SELECT jsonb_agg(to_jsonb(o) ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN app_data.organization_memberships m USING(organization_membership_id) WHERE m.organization_workspace_id IN('$organization','$control_org')),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY invitation_id) FROM app_private.organization_directed_account_invitation_request_claims c WHERE target_app_user_id='$other' AND organization_workspace_id IN('$organization','$control_org')),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY request_id) FROM app_private.organization_project_membership_assignment_request_claims c
      WHERE request_id IN('$other_request','$old_request') OR organization_workspace_id='$control_org'),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY request_id) FROM app_private.organization_project_membership_assignment_audit_events a
      WHERE request_id IN('$other_request','$old_request') OR organization_workspace_id='$control_org'))::text);"
  control_state="$(query "$control_query")"
}
wait_for_lock() {
  local app="$1" key="$2" ready
  for _ in $(seq 1 150); do
    ready="$(query "SELECT EXISTS(SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid=l.pid
      WHERE a.application_name='$app' AND l.granted AND l.locktype='advisory' AND l.objsubid=1
        AND l.database=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND l.classid=((hashtextextended('$key',0)>>32)&4294967295)::oid
        AND l.objid=(hashtextextended('$key',0)&4294967295)::oid);")"
    [[ "$ready" == t ]] && return
    sleep 0.05
  done
  echo "0096/0227 missing lock $app $key" >&2
  cat "$temporary_directory/holder.out" >&2
  if [[ -f "$temporary_directory/waiter.out" ]]; then cat "$temporary_directory/waiter.out" >&2; fi
  exit 1
}
wait_for_account_blocker() {
  local pair
  for _ in $(seq 1 300); do
    pair="$(query "SELECT waiter.pid||'|'||holder.pid||'|'||l.transactionid::text
      FROM pg_stat_activity waiter JOIN LATERAL unnest(pg_blocking_pids(waiter.pid)) blocked(pid) ON true
      JOIN pg_stat_activity holder ON holder.pid=blocked.pid JOIN pg_locks l ON l.pid=waiter.pid AND NOT l.granted
      WHERE waiter.application_name='$waiter_app' AND holder.application_name='$holder_app'
        AND waiter.datid=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND waiter.wait_event_type='Lock' AND l.locktype='transactionid' AND l.transactionid=holder.backend_xid;")"
    [[ -n "$pair" ]] && { echo "0096/0227 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0096/0227 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="assignment-expiry-ready-$label-$run_token"
  holder_app="assignment-expiry-h-$label-$run_token"; waiter_app="assignment-expiry-w-$label-$run_token"
  mkfifo "$temporary_directory/holder.fifo"
  PGAPPNAME="$holder_app" run_psql <"$temporary_directory/holder.fifo" >"$temporary_directory/holder.out" 2>&1 &
  holder_pid=$!
  exec 3>"$temporary_directory/holder.fifo"
  printf "BEGIN; %s SELECT pg_advisory_lock(hashtextextended('%s',0));\n" "$holder_sql" "$ready_key" >&3
  wait_for_lock "$holder_app" "$ready_key"
  PGAPPNAME="$waiter_app" run_psql --command="BEGIN; $waiter_sql COMMIT;" >"$temporary_directory/waiter.out" 2>&1 &
  waiter_pid=$!
  wait_for_account_blocker
  wait_for_lock "$waiter_app" "$waiter_request_key"
  printf '%s %s COMMIT;\n\\q\n' "$claim_query" "$state_query" >&3
  exec 3>&-
  wait "$holder_pid" || { cat "$temporary_directory/holder.out" >&2; exit 1; }
  holder_pid=''
  rm -f "$temporary_directory/holder.fifo"
  wait "$waiter_pid" || status=$?
  waiter_pid=''
  if [[ "$expected" == success ]]; then
    [[ "$status" -eq 0 ]] || { cat "$temporary_directory/waiter.out" >&2; exit 1; }
  else
    [[ "$status" -ne 0 ]] && grep -Fq "ERROR:  42501: organization project membership assignment forbidden" "$temporary_directory/waiter.out" || {
      cat "$temporary_directory/waiter.out" >&2; exit 1;
    }
    [[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out")" == "$(query "$state_query")" ]] || {
      echo '0096/0227 forbidden assignment changed database facts' >&2; exit 1;
    }
  fi
  [[ "$(sed -n '/^CLAIMS:/p' "$temporary_directory/holder.out")" == "$(query "$claim_query")" ]] || {
    echo '0096/0227 expiry changed owner assignment claims, audit or tombstones' >&2; exit 1;
  }
}
assert_expired() {
  local child_count="$1"
  assert_true member-and-workspace "SELECT EXISTS(SELECT FROM app_data.organization_memberships m
      JOIN app_private.account_membership_end_completions_v1 r ON r.deletion_request_id='$cycle'
      WHERE m.organization_membership_id='$parent' AND m.app_user_id='$actor' AND m.active_from_utc='$parent_start'
        AND m.inactive_from_utc=r.ended_at_utc AND m.active_from_utc<m.inactive_from_utc)
    AND (SELECT count(*) FROM app_data.project_memberships WHERE organization_membership_id='$parent')=$child_count
    AND (SELECT count(*) FROM app_data.project_memberships pm
      JOIN app_private.account_membership_end_completions_v1 r ON r.deletion_request_id='$cycle'
      JOIN app_private.organization_project_membership_assignment_request_claims c ON c.project_membership_id=pm.project_membership_id
      WHERE pm.organization_membership_id='$parent' AND pm.inactive_from_utc=r.ended_at_utc
        AND pm.active_from_utc=c.active_from_utc AND pm.active_from_utc<pm.inactive_from_utc
        AND c.actor_app_user_id='$owner' AND c.inactive_from_utc IS NULL)=$child_count
    AND NOT EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id='$actor')
    AND EXISTS (SELECT FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id='$cycle');"
  [[ "$control_state" == "$(query "$control_query")" ]] || { echo '0096/0227 unrelated organization/member changed' >&2; exit 1; }
}
assert_replays() {
  local expiry_receipt="$1" expected_new_receipt="${2:-}" saved
  saved="$(query "$state_query")"
  [[ -n "$expiry_receipt" && "$expiry_receipt" == "$(query "$expire_sql")" && "$(awk -F'|' '{print NF}' <<<"$expiry_receipt")" -eq 3 ]]
  [[ "$old_receipt" == "$(query "$old_sql")" && "$(awk -F'|' '{print NF}' <<<"$old_receipt")" -eq 7 ]]
  if [[ -n "$expected_new_receipt" ]]; then
    [[ "$expected_new_receipt" == "$(query "$new_sql")" && "$(awk -F'|' '{print NF}' <<<"$expected_new_receipt")" -eq 7 ]]
  else
    local status=0
    query "$new_sql" >"$temporary_directory/waiter.out" 2>&1 || status=$?
    [[ "$status" -ne 0 ]] && grep -Fq 'ERROR:  42501: organization project membership assignment forbidden' "$temporary_directory/waiter.out"
    assert_true no-new-claim "SELECT NOT EXISTS(SELECT FROM app_private.organization_project_membership_assignment_request_claims WHERE request_id='$new_request')
      AND NOT EXISTS(SELECT FROM app_private.organization_project_membership_assignment_audit_events WHERE request_id='$new_request')
      AND NOT EXISTS(SELECT FROM app_private.organization_project_membership_assignment_request_tombstones WHERE request_id='$new_request')
      AND NOT EXISTS(SELECT FROM app_data.project_memberships WHERE organization_membership_id='$parent' AND project_id='$new_project');"
  fi
  [[ "$saved" == "$(query "$state_query")" ]] || { echo '0096/0227 replay changed database facts' >&2; exit 1; }
}
control_org="$(create_org independent)"
control_parent="$(create_member "$control_org" "$other")"
control_project="$(create_project "$control_org" independent)"
query "$(assignment_sql "$(new_uuid)" "$control_org" "$control_project" "$control_parent")" >/dev/null

echo '0096 assignment commits before 0227 account expiry obtains the account lock'
new_case assignment-first
run_race assignment-first "$new_sql $pending_sql" "$expire_sql" "account-governance-unlink:$cycle" success
new_receipt="$(sed -n '/^organization-project-membership-assignment:v1|/p' "$temporary_directory/holder.out")"
[[ -n "$new_receipt" ]]
assert_expired 2
assert_replays "$(sed -n "/^$cycle|/p" "$temporary_directory/waiter.out")" "$new_receipt"

echo '0227 account expiry commits before 0096 assignment obtains the account lock'
new_case expiry-first
query "BEGIN; $pending_sql COMMIT;" >/dev/null
run_race expiry-first "$expire_sql" "$new_sql" "organization-project-membership-assignment-request:$new_request" forbidden
assert_expired 1
assert_replays "$(sed -n "/^$cycle|/p" "$temporary_directory/holder.out")"
echo '0096/0227 both transaction orders, original receipts, exact replay and independent organization/member passed.'
