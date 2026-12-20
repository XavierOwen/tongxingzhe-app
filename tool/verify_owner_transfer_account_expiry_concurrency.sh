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
  [[ "$actual" == t ]] || { echo "0098/0227 $1 invariant failed: $actual" >&2; exit 1; }
}
new_uuid() { query 'SELECT gen_random_uuid();'; }
# Hash values and row versions (including value-preserving physical updates) in every application table.
state_query="$(query "SELECT 'SELECT ''STATE:''||md5(jsonb_object_agg(table_name,rows)::text) FROM ('||string_agg(format(
  'SELECT %L AS table_name,coalesce(jsonb_agg(jsonb_build_array(to_jsonb(t),t.tableoid::text,t.ctid::text,t.xmin::text) ORDER BY to_jsonb(t)::text,t.tableoid,t.ctid),''[]''::jsonb) AS rows FROM %I.%I t',
  schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)||') state;'
  FROM pg_catalog.pg_tables WHERE schemaname IN('app_data','app_private');")"
claim_query="SELECT 'CLAIMS:'||md5(jsonb_build_array(
  (SELECT jsonb_agg(to_jsonb(c)-'actor_app_user_id' ORDER BY request_id) FROM app_private.organization_owner_transfer_request_claims c),
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY request_id) FROM app_private.organization_owner_transfer_audit_events a),
  (SELECT jsonb_agg(to_jsonb(t) ORDER BY claim_family,request_id) FROM app_private.organization_owner_transfer_request_tombstones t))::text);"
issuer='https://owner-expiry-concurrency.example.test'
bootstrap() { query "SELECT app_user_id FROM app_data.bootstrap_personal_context('$issuer','$1');"; }
owner_subject="owner-$run_token"
owner="$(bootstrap "$owner_subject")"
other="$(bootstrap "other-$run_token")"
create_org() { query "SELECT organization_workspace_id FROM app_private.create_organization_v1('$owner',gen_random_uuid(),'owner expiry $1 $run_token');"; }
create_member() {
  local invitation
  invitation="$(query "SELECT invitation_id FROM app_private.create_organization_directed_account_invitation_v1('$owner',gen_random_uuid(),'$1','$2');")"
  query "SELECT organization_membership_id FROM app_private.accept_organization_directed_account_invitation_v1('$2','$invitation');"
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
  echo "0098/0227 missing lock $app $key" >&2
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
    [[ -n "$pair" ]] && { echo "0098/0227 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0098/0227 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="owner-expiry-ready-$label-$run_token"
  holder_app="owner-expiry-h-$label-$run_token"; waiter_app="owner-expiry-w-$label-$run_token"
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
    [[ "$status" -ne 0 ]] && grep -Fq "ERROR:  $expected" "$temporary_directory/waiter.out" || {
      cat "$temporary_directory/waiter.out" >&2; exit 1;
    }
    [[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | tail -n 1)" == "$(query "$state_query")" ]] || {
      echo '0098/0227 rejected operation changed database facts' >&2; exit 1;
    }
  fi
  [[ "$(sed -n '/^CLAIMS:/p' "$temporary_directory/holder.out")" == "$(query "$claim_query")" ]] || {
    echo '0098/0227 expiry changed transfer claim payload, audit or tombstones' >&2; exit 1;
  }
}
new_case() {
  local direction="$1" invitation
  actor="$(bootstrap "$direction-$run_token")"
  cycle="$(new_uuid)"; transfer_request="$(new_uuid)"
  if [[ "$direction" == transfer-first ]]; then
    organization="$(query "SELECT organization_workspace_id FROM app_private.create_organization_v1('$actor',gen_random_uuid(),'owner expiry transfer first $run_token');")"
    invitation="$(query "SELECT invitation_id FROM app_private.create_organization_directed_account_invitation_v1('$actor',gen_random_uuid(),'$organization','$other');")"
    target="$(query "SELECT organization_membership_id FROM app_private.accept_organization_directed_account_invitation_v1('$other','$invitation');")"
    source="$(query "SELECT organization_membership_id FROM app_data.organization_memberships WHERE organization_workspace_id='$organization' AND app_user_id='$actor';")"
    transfer_sql="SELECT * FROM app_private.transfer_organization_owner_v1('$actor','$transfer_request','$organization','$target');"
  else
    organization="$(create_org "$direction")"
    target="$(create_member "$organization" "$actor")"
    source="$(query "SELECT organization_membership_id FROM app_data.organization_memberships WHERE organization_workspace_id='$organization' AND app_user_id='$owner';")"
    transfer_sql="SELECT * FROM app_private.transfer_organization_owner_v1('$owner','$transfer_request','$organization','$target');"
  fi
  expire_sql="SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1('$actor','$cycle');"
  pending_sql="SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');
    SET LOCAL session_replication_role=replica;
    UPDATE app_private.account_deletion_current SET effective_at_utc=boundary.at-interval '720 hours',purge_after_utc=boundary.at
      FROM(SELECT clock_timestamp()-interval '1 second' AS at) boundary WHERE app_user_id='$actor';
    UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=attempt.effective_at_utc,purge_after_utc=attempt.purge_after_utc
      FROM app_private.account_deletion_current attempt WHERE claim.request_id=attempt.deletion_request_id AND attempt.app_user_id='$actor';
    SET LOCAL session_replication_role=origin;"
  control_query="SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(u) ORDER BY app_user_id) FROM app_data.app_users u WHERE app_user_id IN('$owner','$other')),
    (SELECT jsonb_agg(to_jsonb(w) ORDER BY workspace_id) FROM app_data.workspaces w WHERE workspace_id='$control_org' OR personal_owner_app_user_id IN('$owner','$other')),
    (SELECT jsonb_agg(to_jsonb(m) ORDER BY organization_membership_id) FROM app_data.organization_memberships m WHERE organization_workspace_id='$control_org'),
    (SELECT jsonb_agg(to_jsonb(o) ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN app_data.organization_memberships m USING(organization_membership_id) WHERE m.organization_workspace_id='$control_org'),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY request_id) FROM app_private.organization_owner_transfer_request_claims c WHERE organization_workspace_id='$control_org'),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY request_id) FROM app_private.organization_owner_transfer_audit_events a WHERE organization_workspace_id='$control_org'))::text);"
  control_state="$(query "$control_query")"
}
assert_expired() {
  assert_true expired "SELECT NOT EXISTS(SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id='$actor')
    AND EXISTS(SELECT FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id='$cycle')
    AND EXISTS(SELECT FROM app_private.account_membership_end_completions_v1 WHERE deletion_request_id='$cycle')
    AND EXISTS(SELECT FROM app_data.organization_memberships m JOIN app_private.account_membership_end_completions_v1 c ON c.deletion_request_id='$cycle'
      WHERE m.app_user_id='$actor' AND m.organization_workspace_id='$organization' AND m.inactive_from_utc=c.ended_at_utc);"
  [[ "$control_state" == "$(query "$control_query")" ]] || { echo '0098/0227 independent control changed' >&2; exit 1; }
}
assert_replays() {
  local receipt="$1" saved status=0
  saved="$(query "$state_query")"
  [[ -n "$receipt" && "$receipt" == "$(query "$expire_sql")" && "$(awk -F'|' '{print NF}' <<<"$receipt")" -eq 3 ]]
  query "$transfer_sql" >"$temporary_directory/waiter.out" 2>&1 || status=$?
  [[ "$status" -ne 0 ]]
  grep -Eq 'ERROR:  (42501|22023): organization owner transfer (forbidden|idempotency conflict)' "$temporary_directory/waiter.out"
  [[ "$saved" == "$(query "$state_query")" ]] || { echo '0098/0227 replay changed data' >&2; exit 1; }
}
control_org="$(create_org independent)"
create_member "$control_org" "$other" >/dev/null

echo '0098 transfer before 0227 expiry'
new_case transfer-first
run_race transfer-first "$transfer_sql $state_query $transfer_sql $state_query $pending_sql" "$expire_sql" "account-governance-unlink:$cycle" '40001: account expiry scope changed'
[[ "$(sed -n '/^organization-owner-transfer:v1|/p' "$temporary_directory/holder.out" | sort -u | wc -l | tr -d ' ')" == 1 ]]
[[ "$(sed -n '/^organization-owner-transfer:v1|/p' "$temporary_directory/holder.out" | wc -l | tr -d ' ')" == 2 ]]
[[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | head -n 1)" == "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | sed -n '2p')" ]] || { echo '0098 active replay wrote data' >&2; exit 1; }
assert_true transferred "SELECT EXISTS(SELECT FROM app_private.organization_owner_transfer_request_claims WHERE request_id='$transfer_request' AND actor_app_user_id='$actor')
  AND EXISTS(SELECT FROM app_data.organization_owner_assignments WHERE organization_membership_id='$target' AND inactive_from_utc IS NULL)
  AND EXISTS(SELECT FROM app_data.organization_owner_assignments WHERE organization_membership_id='$source' AND inactive_from_utc IS NOT NULL);"
expiry_receipt="$(query "$expire_sql")"
assert_expired
assert_true unlinked "SELECT EXISTS(SELECT FROM app_private.organization_owner_transfer_request_claims WHERE request_id='$transfer_request' AND actor_app_user_id IS NULL);"
assert_replays "$expiry_receipt"

echo '0227 target expiry before 0098 transfer'
new_case expiry-first
query "BEGIN; $pending_sql COMMIT;" >/dev/null
run_race expiry-first "$expire_sql" "$transfer_sql" "organization-owner-transfer-request:$transfer_request" '42501: organization owner transfer forbidden'
assert_expired
assert_true no-transfer "SELECT NOT EXISTS(SELECT FROM app_private.organization_owner_transfer_request_claims WHERE request_id='$transfer_request')
  AND NOT EXISTS(SELECT FROM app_private.organization_owner_transfer_audit_events WHERE request_id='$transfer_request')
  AND EXISTS(SELECT FROM app_data.organization_owner_assignments WHERE organization_membership_id='$source' AND inactive_from_utc IS NULL)
  AND NOT EXISTS(SELECT FROM app_data.organization_owner_assignments WHERE organization_membership_id='$target');"
assert_replays "$(sed -n "/^$cycle|/p" "$temporary_directory/holder.out")"
echo '0098/0227 both orders, lock waits, claims, replay and independent controls passed.'
