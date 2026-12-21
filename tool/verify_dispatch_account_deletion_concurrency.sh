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
  [[ "$actual" == t ]] || { echo "0131/0133 $1 invariant failed: $actual" >&2; exit 1; }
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
  echo "0131/0133 missing lock $app $key" >&2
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
    [[ -n "$pair" ]] && { echo "0131/0133 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0131/0133 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="dispatch-deletion-ready-$label-$run_token"
  holder_app="dispatch-deletion-h-$label-$run_token"; waiter_app="dispatch-deletion-w-$label-$run_token"
  mkfifo "$temporary_directory/holder.fifo"
  PGAPPNAME="$holder_app" run_psql <"$temporary_directory/holder.fifo" >"$temporary_directory/holder.out" 2>&1 &
  holder_pid=$!
  exec 3>"$temporary_directory/holder.fifo"
  printf "BEGIN; %s SELECT pg_advisory_lock(hashtextextended('%s',0));\n" "$holder_sql" "$ready_key" >&3
  wait_for_lock "$holder_app" "$ready_key"
  PGAPPNAME="$waiter_app" run_psql --command="BEGIN; $waiter_sql COMMIT;" >"$temporary_directory/waiter.out" 2>&1 &
  waiter_pid=$!
  wait_for_account_blocker
  if [[ "$waiter_request_key" != transaction ]]; then
    wait_for_lock "$waiter_app" "$waiter_request_key"
  fi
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
      echo '0131/0133 rejected operation changed database facts' >&2; exit 1;
    }
  fi
}
issuer='https://dispatch-deletion.example.test'
new_case() {
  local label="$1"
  IFS='|' read -r actor workspace project <<<"$(query "SELECT app_user_id,workspace_id,project_id
    FROM app_data.bootstrap_personal_context('$issuer','$label-$run_token');")"
  query "SELECT project_id FROM app_data.list_personal_project_contexts('$issuer','$label-$run_token') WHERE is_current;" >/dev/null
  dispatch_request="$(new_uuid)"; cycle="$(new_uuid)"
  target_one="$(query "SELECT target->>'target_id' FROM app_data.create_promotion_target(
    '$actor','$workspace','$project','person','Synthetic dispatch $label one','+1 312 555 0131',NULL,'$label-one-$run_token');")"
  target_two="$(query "SELECT target->>'target_id' FROM app_data.create_promotion_target(
    '$actor','$workspace','$project','person','Synthetic dispatch $label two','+1 312 555 0132',NULL,'$label-two-$run_token');")"
  query "UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
    WHERE promotion_target_id IN('$target_one','$target_two');" >/dev/null
  dispatch="SELECT 'DISPATCH:'||jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id)::text
    FROM app_private.dispatch_assigned_personal_target_expiry_v1('$actor','$workspace','$project','$dispatch_request') d;"
  request="SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');"
}
new_case independent
query "$dispatch" >/dev/null
control_actor="$actor"; control_request="$dispatch_request"; control_one="$target_one"; control_two="$target_two"
control_query="SELECT md5(jsonb_build_array(
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.app_users t WHERE app_user_id='$control_actor'),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) ORDER BY promotion_target_id)
    FROM app_data.promotion_targets t WHERE promotion_target_id IN('$control_one','$control_two')),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) ORDER BY request_id)
    FROM app_private.personal_target_expiry_dispatch_requests_v1 t WHERE actor_app_user_id='$control_actor' AND request_id='$control_request'),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) ORDER BY unit_ordinal)
    FROM app_private.personal_target_expiry_dispatch_units_v1 t WHERE actor_app_user_id='$control_actor' AND request_id='$control_request'))::text);"
control_state="$(query "$control_query")"
assert_control() {
  [[ "$control_state" == "$(query "$control_query")" ]] || { echo '0131 independent dispatch changed' >&2; exit 1; }
}
assert_terminal() {
  assert_true terminal "SELECT (SELECT count(*) FROM app_data.promotion_targets WHERE promotion_target_id IN('$target_one','$target_two')
      AND status='anonymized' AND phone IS NULL AND email IS NULL)=2
    AND (SELECT count(*) FROM app_private.personal_target_expiry_dispatch_units_v1
      WHERE actor_app_user_id='$actor' AND request_id='$dispatch_request' AND outcome='expired')=2
    AND app_private.personal_target_expiry_dispatch_receipt_valid_v1('$actor','$dispatch_request');"
}
assert_pending_dispatch_rejected() {
  local saved status=0
  saved="$(query "$state_query")"
  run_psql --command="$dispatch" >"$temporary_directory/waiter.out" 2>&1 || status=$?
  [[ "$status" -ne 0 ]] && grep -Fq 'ERROR:  42501: personal target expiry dispatch is forbidden' "$temporary_directory/waiter.out" || {
    cat "$temporary_directory/waiter.out" >&2; exit 1;
  }
  [[ "$saved" == "$(query "$state_query")" ]] || { echo '0131 forbidden replay wrote rows' >&2; exit 1; }
  assert_control
}

echo '0131 nonempty dispatch before 0133 deletion'
new_case dispatch-first
run_race dispatch-first "$dispatch $state_query $dispatch $state_query" "$request" "account-deletion-request:$cycle" success
first="$(sed -n 's/^DISPATCH://p' "$temporary_directory/holder.out" | head -n 1)"
second="$(sed -n 's/^DISPATCH://p' "$temporary_directory/holder.out" | sed -n '2p')"
[[ -n "$first" && "$first" == "$second" ]] || { echo '0131 active dispatch receipt replay differs' >&2; exit 1; }
[[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | head -n 1)" == "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | sed -n '2p')" ]] || {
  echo '0131 active dispatch replay changed physical rows' >&2; exit 1;
}
# The rejection check below reuses waiter.out, so save the request receipt first.
receipt="$(sed -n '/^account-deletion-request:v1|/p' "$temporary_directory/waiter.out")"
assert_terminal
assert_pending_dispatch_rejected
saved="$(query "$state_query")"
[[ -n "$receipt" && "$receipt" == "$(query "$request")" ]] || { echo '0133 deletion request receipt replay differs or is missing' >&2; exit 1; }
[[ "$saved" == "$(query "$state_query")" ]] || { echo '0133 deletion request replay changed physical rows' >&2; exit 1; }
echo '0133 deletion before 0131 nonempty dispatch'
new_case deletion-first
run_race deletion-first "$request" "$dispatch" "$actor:$dispatch_request" '42501: personal target expiry dispatch is forbidden'
assert_true no-dispatch "SELECT NOT EXISTS(SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1
  WHERE actor_app_user_id='$actor' AND request_id='$dispatch_request')
  AND (SELECT count(*) FROM app_data.promotion_targets WHERE promotion_target_id IN('$target_one','$target_two') AND status='active')=2;"
assert_pending_dispatch_rejected
assert_control
echo '0131/0133 both orders, terminal receipts, pending rejection and independent dispatch passed.'
