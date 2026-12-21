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
  [[ "$actual" == t ]] || { echo "0111/0133 $1 invariant failed: $actual" >&2; exit 1; }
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
  echo "0111/0133 missing lock $app $key" >&2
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
    [[ -n "$pair" ]] && { echo "0111/0133 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0111/0133 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="csv-deletion-ready-$label-$run_token"
  holder_app="csv-deletion-h-$label-$run_token"; waiter_app="csv-deletion-w-$label-$run_token"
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
      echo '0111/0133 rejected operation changed database facts' >&2; exit 1;
    }
  fi
}
issuer='https://csv-deletion.example.test'
new_context() {
  query "SELECT app_user_id,workspace_id,project_id FROM app_data.bootstrap_personal_context('$issuer','$1-$run_token');"
}
rows='[{"target_type":"person","display_name":"Synthetic CSV deletion target","phone":"+1 312 555 0901","email":"csv-deletion@example.test"}]'
preview_sql() {
  printf "SELECT 'PREVIEW:'||preview_id::text FROM app_data.preview_personal_target_csv_import_v1('%s','%s','%s','%s'::jsonb);" "$issuer" "$1-$run_token" "$2" "$rows"
}
new_case() {
  subject="$1"
  IFS='|' read -r actor workspace project <<<"$(new_context "$subject")"
  cycle="$(new_uuid)"
  preview="$(preview_sql "$subject" "$project")"
  request="SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');"
}
IFS='|' read -r control control_workspace control_project <<<"$(new_context control)"
control_preview="$(query "$(preview_sql control "$control_project")")"
control_preview="${control_preview#PREVIEW:}"
[[ "$control_preview" =~ ^[0-9a-f-]{36}$ ]]
control_query="SELECT md5(jsonb_build_array(
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.app_users t WHERE app_user_id='$control'),
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.workspaces t WHERE workspace_id='$control_workspace'),
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_private.personal_target_csv_import_previews t WHERE preview_id='$control_preview'))::text);"
control_state="$(query "$control_query")"
assert_control() {
  [[ "$control_state" == "$(query "$control_query")" ]] || { echo '0111/0133 independent preview changed' >&2; exit 1; }
}
assert_request_replay() {
  local receipt="$1" saved
  saved="$(query "$state_query")"
  [[ -n "$receipt" && "$receipt" == "$(query "$request")" && "$(awk -F'|' '{print NF}' <<<"$receipt")" -eq 4 ]]
  [[ "$saved" == "$(query "$state_query")" ]] || { echo '0133 request replay wrote rows' >&2; exit 1; }
  assert_control
}
echo '0111 CSV preview before 0133 deletion request'
new_case preview-first
run_race preview-first "$preview" "$request" "account-deletion-request:$cycle" success
preview_id="$(sed -n 's/^PREVIEW://p' "$temporary_directory/holder.out")"
[[ "$preview_id" =~ ^[0-9a-f-]{36}$ ]]
assert_true preview-preserved "SELECT EXISTS(SELECT FROM app_private.personal_target_csv_import_previews
  WHERE preview_id='$preview_id' AND actor_app_user_id='$actor' AND project_id='$project' AND workspace_id='$workspace')
  AND EXISTS(SELECT FROM app_data.app_users WHERE app_user_id='$actor' AND status='deletion_pending');"
assert_request_replay "$(sed -n '/^account-deletion-request:v1|/p' "$temporary_directory/waiter.out")"

echo '0133 deletion request before 0111 CSV preview'
new_case deletion-first
run_race deletion-first "$request" "$preview" transaction '42501: personal target CSV import scope is forbidden'
assert_true no-preview "SELECT NOT EXISTS(SELECT FROM app_private.personal_target_csv_import_previews WHERE actor_app_user_id='$actor')
  AND EXISTS(SELECT FROM app_data.app_users WHERE app_user_id='$actor' AND status='deletion_pending');"
assert_request_replay "$(sed -n '/^account-deletion-request:v1|/p' "$temporary_directory/holder.out")"
echo '0111/0133 both orders, exact lock waits, rejected writes, request replay and independent preview passed.'
