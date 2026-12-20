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
  [[ "$actual" == t ]] || { echo "0133/0227 $1 invariant failed: $actual" >&2; exit 1; }
}
new_uuid() { query 'SELECT gen_random_uuid();'; }
# Hash values and row versions (including value-preserving physical updates) in every application table.
state_query="$(query "SELECT 'SELECT ''STATE:''||md5(jsonb_object_agg(table_name,rows)::text) FROM ('||string_agg(format(
  'SELECT %L AS table_name,coalesce(jsonb_agg(jsonb_build_array(to_jsonb(t),t.tableoid::text,t.ctid::text,t.xmin::text) ORDER BY to_jsonb(t)::text,t.tableoid,t.ctid),''[]''::jsonb) AS rows FROM %I.%I t',
  schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)||') state;'
  FROM pg_catalog.pg_tables WHERE schemaname IN('app_data','app_private');")"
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
  echo "0133/0227 missing lock $app $key" >&2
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
    [[ -n "$pair" ]] && { echo "0133/0227 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0133/0227 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="restore-expiry-ready-$label-$run_token"
  holder_app="restore-expiry-h-$label-$run_token"; waiter_app="restore-expiry-w-$label-$run_token"
  mkfifo "$temporary_directory/holder.fifo"
  PGAPPNAME="$holder_app" run_psql <"$temporary_directory/holder.fifo" >"$temporary_directory/holder.out" 2>&1 &
  holder_pid=$!
  exec 3>"$temporary_directory/holder.fifo"
  printf "BEGIN; %s SELECT pg_advisory_lock(hashtextextended('%s',0));\n" "$holder_sql" "$ready_key" >&3
  wait_for_lock "$holder_app" "$ready_key"
  if [[ "$label" == restore-first ]]; then
    assert_true before-deadline "SELECT clock_timestamp()<purge_after_utc FROM app_private.account_deletion_current WHERE app_user_id='$actor';"
    wait_until_due
  fi
  PGAPPNAME="$waiter_app" run_psql --command="BEGIN; $waiter_sql COMMIT;" >"$temporary_directory/waiter.out" 2>&1 &
  waiter_pid=$!
  wait_for_account_blocker
  wait_for_lock "$waiter_app" "$waiter_request_key"
  printf '%s COMMIT;\n\\q\n' "$state_query" >&3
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
      echo '0133/0227 rejected operation changed database facts' >&2; exit 1;
    }
  fi
}
new_actor() { query "SELECT app_user_id FROM app_data.bootstrap_personal_context('https://restore-expiry.example.test','$1-$run_token');"; }
new_case() {
  actor="$(new_actor "$1")"; cycle="$(new_uuid)"; restoration="$(new_uuid)"
  restore_sql="SELECT * FROM app_private.restore_account_v1('$actor','$restoration','$cycle');"
  expire_sql="SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1('$actor','$cycle');"
  query "SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');" >/dev/null
}
set_deadline() {
  local offset="$1"
  query "BEGIN; SET LOCAL session_replication_role=replica;
    UPDATE app_private.account_deletion_current SET effective_at_utc=boundary.at-interval '720 hours',purge_after_utc=boundary.at
      FROM(SELECT clock_timestamp()+interval '$offset' AS at) boundary WHERE app_user_id='$actor';
    UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=attempt.effective_at_utc,purge_after_utc=attempt.purge_after_utc
      FROM app_private.account_deletion_current attempt WHERE claim.request_id=attempt.deletion_request_id AND attempt.app_user_id='$actor';
    SET LOCAL session_replication_role=origin; COMMIT;" >/dev/null
}
wait_until_due() {
  for _ in $(seq 1 300); do
    [[ "$(query "SELECT clock_timestamp()>=purge_after_utc FROM app_private.account_deletion_current WHERE app_user_id='$actor';")" == t ]] && return
    sleep 0.05
  done
  echo '0133/0227 synthetic deadline did not pass' >&2; exit 1
}
control="$(new_actor independent)"
control_query="SELECT md5(jsonb_build_array(
  (SELECT to_jsonb(u) FROM app_data.app_users u WHERE app_user_id='$control'),
  (SELECT jsonb_agg(to_jsonb(w) ORDER BY workspace_id) FROM app_data.workspaces w WHERE personal_owner_app_user_id='$control'))::text);"
control_state="$(query "$control_query")"
echo '0133 restore before 0227 expiry'
new_case restore-first
set_deadline '8 seconds'
run_race restore-first "$restore_sql" "$expire_sql" "account-governance-unlink:$cycle" '55000: account expiry unavailable'
restore_receipt="$(sed -n '/^account-deletion-restore:v1|/p' "$temporary_directory/holder.out")"
[[ -n "$restore_receipt" ]]
assert_true restored "SELECT status='active' FROM app_data.app_users WHERE app_user_id='$actor';"
saved="$(query "$state_query")"
[[ "$restore_receipt" == "$(query "$restore_sql")" ]]
[[ "$saved" == "$(query "$state_query")" ]]
[[ "$control_state" == "$(query "$control_query")" ]]

echo '0227 expiry before 0133 restore'
new_case expiry-first
set_deadline '-1 second'
run_race expiry-first "$expire_sql" "$restore_sql" "account-deletion-restore-request:$restoration" '22023: account restoration idempotency conflict'
expiry_receipt="$(sed -n "/^$cycle|/p" "$temporary_directory/holder.out")"
[[ -n "$expiry_receipt" && "$(awk -F'|' '{print NF}' <<<"$expiry_receipt")" -eq 3 ]]
assert_true expired "SELECT NOT EXISTS(SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id='$actor')
  AND EXISTS(SELECT FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id='$cycle')
  AND EXISTS(SELECT FROM app_private.account_membership_end_completions_v1 WHERE deletion_request_id='$cycle')
  AND NOT EXISTS(SELECT FROM app_private.account_deletion_restore_claims WHERE request_id='$restoration');"
saved="$(query "$state_query")"
[[ "$expiry_receipt" == "$(query "$expire_sql")" ]]
[[ "$saved" == "$(query "$state_query")" ]]
[[ "$control_state" == "$(query "$control_query")" ]]
echo '0133/0227 both orders, deadline, exact replay and independent controls passed.'
