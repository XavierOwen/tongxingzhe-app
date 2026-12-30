#!/usr/bin/env bash

set -euo pipefail

# Two independent sessions exercise the 6CB current-city lineage lock and
# the authorization/revocation lock order.  The setup deliberately commits
# synthetic, value-free snapshots because the ordinary fixture rolls back
# before the concurrency runner starts.  The committed namespace is unique to
# this script and is retained for dump/restore verification.
: "${DATABASE_URL:?请设置 DATABASE_URL，例如 postgresql://user:password@host/database}"

psql_command="${PSQL_COMMAND:-psql}"
if ! command -v "${psql_command}" >/dev/null 2>&1; then
  echo '找不到 psql；请安装 PostgreSQL client 或设置 PSQL_COMMAND。' >&2
  exit 1
fi

export PGOPTIONS="${PGOPTIONS:-} -c statement_timeout=30000 -c lock_timeout=15000"

# Wrappers must exec the actual client, or terminate and reap it on TERM.
# A wrapper must not start clients after it exits.
psql_base=(
  "${psql_command}"
  "${DATABASE_URL}"
  --no-psqlrc
  --set=ON_ERROR_STOP=1
)

holder_fd=''
run_psql() (
  if [[ -n "${holder_fd}" ]]; then exec 3>&-; fi
  "${psql_base[@]}" "$@"
)

run_psql_background() {
  if [[ -n "${holder_fd}" ]]; then exec 3>&-; fi
  exec "${psql_base[@]}" "$@"
}

temporary_directory="$(mktemp -d)"
child_pids=()
application_prefix="6cb-$$-${temporary_directory##*/}"
holder_application="${application_prefix}-holder"
waiter_application="${application_prefix}-waiter"
observed_pg_pid=''

cleanup() {
  local pid
  # EOF closes the holder's transaction first. Children never inherit this FD.
  if [[ -n "${holder_fd}" ]]; then exec 3>&-; holder_fd=''; fi
  # Each owned job is an actual client or a wrapper that terminates/reaps on TERM.
  for pid in "${child_pids[@]:-}"; do
    if [[ -n "${pid}" ]] && kill -0 "${pid}" >/dev/null 2>&1; then
      kill -TERM "${pid}" >/dev/null 2>&1 || true
      kill -CONT "${pid}" >/dev/null 2>&1 || true
    fi
  done
  for pid in "${child_pids[@]:-}"; do
    if [[ -n "${pid}" ]]; then
      wait "${pid}" >/dev/null 2>&1 || true
    fi
  done
  # Scan after client jobs exit; wrappers must not start clients after exit.
  # Terminate only this invocation's uniquely named sessions in this database.
  run_psql --quiet --command="
    SELECT pg_terminate_backend(pid) FROM pg_stat_activity
    WHERE datname = current_database() AND pid <> pg_backend_pid()
      AND application_name IN ('${holder_application}', '${waiter_application}');
  " >/dev/null 2>&1 || true
  rm -f "${temporary_directory}"/*.out "${temporary_directory}"/*.fifo
  rmdir "${temporary_directory}"
}
trap cleanup EXIT

wait_for_lock_holder() {
  local lock_name="$1" holder_pid="$2" holder_output="$3" application_name="$4" probe
  for _ in $(seq 1 100); do
    probe="$(run_psql --tuples-only --no-align --command="
      SELECT activity.pid FROM pg_stat_activity AS activity
      JOIN pg_locks AS lock_row ON lock_row.pid = activity.pid
      WHERE activity.datname = current_database() AND activity.application_name = '${application_name}'
        AND lock_row.locktype = 'advisory' AND lock_row.granted
        AND lock_row.database = (SELECT oid FROM pg_database WHERE datname = current_database())
        AND lock_row.classid::bigint = ((hashtextextended('${lock_name}', 0) >> 32) & 4294967295)
        AND lock_row.objid::bigint = (hashtextextended('${lock_name}', 0) & 4294967295)
        AND lock_row.objsubid = 1;
    " | tr -d '[:space:]')"
    if [[ "${probe}" =~ ^[0-9]+$ ]]; then
      observed_pg_pid="${probe}"
      echo "${application_name}: PostgreSQL PID ${probe}, exact ready lock ${lock_name}"
      return
    fi
    if ! kill -0 "${holder_pid}" >/dev/null 2>&1; then
      echo "并发持锁会话过早退出：${lock_name}" >&2
      sed -n '1,160p' "${holder_output}" >&2
      exit 1
    fi
    sleep 0.1
  done
  echo "没有观察到并发 ready lock：${lock_name}" >&2
  sed -n '1,160p' "${holder_output}" >&2
  exit 1
}

wait_for_session() {
  local application_name="$1" process_pid="$2" output="$3" probe
  for _ in $(seq 1 100); do
    probe="$(run_psql --tuples-only --no-align --command="
      SELECT pid FROM pg_stat_activity
      WHERE datname = current_database() AND application_name = '${application_name}';
    " | tr -d '[:space:]')"
    if [[ "${probe}" =~ ^[0-9]+$ ]]; then observed_pg_pid="${probe}"; return; fi
    if ! kill -0 "${process_pid}" >/dev/null 2>&1; then
      echo "并发等待会话过早退出：${application_name}" >&2
      sed -n '1,160p' "${output}" >&2
      exit 1
    fi
    sleep 0.1
  done
  echo "没有观察到指定 PostgreSQL 会话：${application_name}" >&2
  sed -n '1,160p' "${output}" >&2
  exit 1
}

wait_for_advisory_waiter() {
  local lock_name="$1" waiter_pid="$2" waiter_output="$3" application_name="$4" waiter_pg_pid="$5" holder_pg_pid="$6" waiting
  for _ in $(seq 1 100); do
    waiting="$(run_psql --tuples-only --no-align --command="
      WITH lock_key AS (
        SELECT
          ((hashtextextended('${lock_name}', 0) >> 32) & 4294967295)::bigint AS classid,
          (hashtextextended('${lock_name}', 0) & 4294967295)::bigint AS objid,
          (SELECT oid FROM pg_database WHERE datname = current_database()) AS database_id
      )
      SELECT EXISTS (
        SELECT 1 FROM pg_locks AS lock_row CROSS JOIN lock_key
        JOIN pg_stat_activity AS activity ON activity.pid = lock_row.pid
        WHERE lock_row.locktype = 'advisory'
          AND NOT lock_row.granted
          AND lock_row.database = lock_key.database_id
          AND lock_row.classid::bigint = lock_key.classid
          AND lock_row.objid::bigint = lock_key.objid
          AND lock_row.objsubid = 1
          AND activity.application_name = '${application_name}' AND activity.pid = ${waiter_pg_pid}
          AND ${holder_pg_pid} = ANY(pg_blocking_pids(activity.pid))
          AND EXISTS (SELECT 1 FROM pg_locks AS held
            WHERE held.pid = ${holder_pg_pid} AND held.granted AND held.locktype = 'advisory'
              AND held.database = lock_row.database AND held.classid = lock_row.classid
              AND held.objid = lock_row.objid AND held.objsubid = lock_row.objsubid)
      );
    " | tr -d '[:space:]')"
    if [[ "${waiting}" == 't' ]]; then
      echo "${application_name}: PostgreSQL PID ${waiter_pg_pid}, exact ${lock_name}, blocker PID ${holder_pg_pid}"
      return
    fi
    if ! kill -0 "${waiter_pid}" >/dev/null 2>&1; then
      echo "并发等待会话过早退出：${lock_name}" >&2
      sed -n '1,160p' "${waiter_output}" >&2
      exit 1
    fi
    sleep 0.1
  done
  echo "没有观察到并发等待 lock：${lock_name}" >&2
  sed -n '1,160p' "${waiter_output}" >&2
  exit 1
}

# The holder reads SQL from a FIFO, keeping its transaction open until the
# exact waiter is observed. Only the parent owns FD 3; clients close it.
start_holder() {
  local ready_lock="$1" output="$2" sql="$3"
  mkfifo "${temporary_directory}/holder.fifo"
  PGAPPNAME="${holder_application}" run_psql_background --quiet \
    <"${temporary_directory}/holder.fifo" >"${output}" 2>&1 &
  holder_pid=$!
  child_pids+=("${holder_pid}")
  exec 3>"${temporary_directory}/holder.fifo"
  holder_fd='3'
  printf '%s\n' "${sql}
    SELECT pg_advisory_lock(hashtextextended('${ready_lock}', 0));" >&"${holder_fd}"
  wait_for_lock_holder "${ready_lock}" "${holder_pid}" "${output}" "${holder_application}"
  holder_pg_pid="${observed_pg_pid}"
}

release_holder() {
  local ready_lock="$1" after_commit="${2:-}"
  printf '%s\n' "COMMIT; ${after_commit}
    SELECT pg_advisory_unlock(hashtextextended('${ready_lock}', 0));" >&"${holder_fd}"
  exec 3>&-
  holder_fd=''
  rm -f "${temporary_directory}/holder.fifo"
}

wait_for_holder_waiter() {
  local lock_name="$1" waiter_pid="$2" output="$3"
  wait_for_session "${waiter_application}" "${waiter_pid}" "${output}"
  wait_for_advisory_waiter "${lock_name}" "${waiter_pid}" "${output}" \
    "${waiter_application}" "${observed_pg_pid}" "${holder_pg_pid}"
}

lineage_prefix='management-current-city-snapshot-replacement-lineage'
replacement_project='6cbc3000-0000-4000-8000-000000000001'
replacement_workspace='6cbc2000-0000-4000-8000-000000000001'
replacement_user_one='6cbc1000-0000-4000-8000-000000000001'
replacement_user_two='6cbc1000-0000-4000-8000-000000000002'
replacement_capability_one='6cbc6000-0000-4000-8000-000000000001'
replacement_capability_two='6cbc6000-0000-4000-8000-000000000002'
lineage_lock_name="${lineage_prefix}:${replacement_project}:management-region-report:contact_sessions_by_current_city_two_periods"

organization_lock_one="organization-membership:${replacement_workspace}:${replacement_user_one}"
project_lock_one="project-membership:${replacement_project}:${replacement_user_one}"
capability_lock_one="management-report-capability:${replacement_project}:${replacement_user_one}:release_management_reports"
organization_lock_two="organization-membership:${replacement_workspace}:${replacement_user_two}"
project_lock_two="project-membership:${replacement_project}:${replacement_user_two}"
capability_lock_two="management-report-capability:${replacement_project}:${replacement_user_two}:release_management_reports"

echo '建立 6CB-concurrency synthetic current-city snapshots。'
run_psql <<'SQL'
BEGIN;

INSERT INTO app_data.app_users (app_user_id, status) VALUES
  ('6cbc1000-0000-4000-8000-000000000001'::uuid, 'active'),
  ('6cbc1000-0000-4000-8000-000000000002'::uuid, 'active');

INSERT INTO app_data.workspaces (
  workspace_id, workspace_kind, display_name, deleted_at
) VALUES (
  '6cbc2000-0000-4000-8000-000000000001'::uuid,
  'organization', '6CB concurrency organization', NULL
);

INSERT INTO app_data.projects (
  project_id, workspace_id, display_name, status, is_personal_default
) VALUES (
  '6cbc3000-0000-4000-8000-000000000001'::uuid,
  '6cbc2000-0000-4000-8000-000000000001'::uuid,
  '6CB concurrency project', 'active', false
);

INSERT INTO app_data.organization_memberships (
  organization_membership_id, organization_workspace_id, app_user_id,
  active_from_utc, inactive_from_utc
) VALUES
  (
    '6cbc4000-0000-4000-8000-000000000001'::uuid,
    '6cbc2000-0000-4000-8000-000000000001'::uuid,
    '6cbc1000-0000-4000-8000-000000000001'::uuid,
    '2025-01-01T00:00:00Z', NULL
  ),
  (
    '6cbc4000-0000-4000-8000-000000000002'::uuid,
    '6cbc2000-0000-4000-8000-000000000001'::uuid,
    '6cbc1000-0000-4000-8000-000000000002'::uuid,
    '2025-01-01T00:00:00Z', NULL
  );

INSERT INTO app_data.organization_owner_assignments (
  organization_owner_assignment_id,
  organization_membership_id,
  active_from_utc,
  inactive_from_utc
) VALUES (
  '6cbc7000-0000-4000-8000-000000000001'::uuid,
  '6cbc4000-0000-4000-8000-000000000001'::uuid,
  transaction_timestamp(),
  NULL
);

INSERT INTO app_data.project_memberships (
  project_membership_id, organization_membership_id, project_id,
  active_from_utc, inactive_from_utc
) VALUES
  (
    '6cbc5000-0000-4000-8000-000000000001'::uuid,
    '6cbc4000-0000-4000-8000-000000000001'::uuid,
    '6cbc3000-0000-4000-8000-000000000001'::uuid,
    '2025-01-01T00:00:00Z', NULL
  ),
  (
    '6cbc5000-0000-4000-8000-000000000002'::uuid,
    '6cbc4000-0000-4000-8000-000000000002'::uuid,
    '6cbc3000-0000-4000-8000-000000000001'::uuid,
    '2025-01-01T00:00:00Z', NULL
  );

INSERT INTO app_data.management_report_capability_grants (
  capability_grant_id, project_membership_id, capability_id,
  active_from_utc, inactive_from_utc
) VALUES
  (
    '6cbc6000-0000-4000-8000-000000000001'::uuid,
    '6cbc5000-0000-4000-8000-000000000001'::uuid,
    'release_management_reports', '2025-01-01T00:00:00Z', NULL
  ),
  (
    '6cbc6000-0000-4000-8000-000000000002'::uuid,
    '6cbc5000-0000-4000-8000-000000000002'::uuid,
    'release_management_reports', '2025-01-01T00:00:00Z', NULL
  );

INSERT INTO app_private.project_reporting_time_zone_versions (
  project_id, version_number, expected_version, change_request_id,
  requested_by_app_user_id, reporting_time_zone, period_boundary_id,
  effective_from_utc, requested_at_utc
) VALUES (
  '6cbc3000-0000-4000-8000-000000000001'::uuid,
  1, 0, '6cbc8000-0000-4000-8000-000000000001'::uuid,
  '6cbc1000-0000-4000-8000-000000000001'::uuid, 'UTC',
  'iso_week_monday_v1', '2025-01-01T00:00:00Z', '2025-01-01T00:00:00Z'
);

INSERT INTO app_data.canonical_region_tree_releases (
  tree_version, lifecycle_state, is_current, published_at_utc, content_fingerprint
) VALUES ('fixture-6cb-concurrency-v1', 'draft', false, NULL, NULL);
INSERT INTO app_data.canonical_region_versions (
  region_id, tree_version, parent_region_id, canonical_name, kind
) VALUES
  ('fixture-6cbc-country', 'fixture-6cb-concurrency-v1', NULL,
    '6CBC Country', 'country'),
  ('fixture-6cbc-city', 'fixture-6cb-concurrency-v1', 'fixture-6cbc-country',
    '6CBC City', 'city');
INSERT INTO app_data.canonical_region_boundaries (
  boundary_id, region_id, tree_version, boundary
) VALUES (
  'fixture-6cbc-city-boundary', 'fixture-6cbc-city',
  'fixture-6cb-concurrency-v1',
  polygon '((-88.00,41.60),(-87.90,41.60),(-87.90,41.70),(-88.00,41.70))'
);
SELECT app_private.publish_canonical_region_tree_v1(
  'fixture-6cb-concurrency-v1', true
);

-- Build complete current-city report documents.  Every candidate is
-- in the same project/report/version/privacy/source/period/tree contract;
-- only cutoff, publication time and source watermark advance.
WITH snapshots(
  snapshot_id, release_request_id, created_by_app_user_id,
  data_cutoff_utc, released_at_utc, previous_snapshot_id, source_change_sequence
) AS (
  VALUES
    (
      '6cbca000-0000-4000-8000-000000000001'::uuid,
      '6cbcb000-0000-4000-8000-000000000001'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-02-05T12:00:00Z'::timestamptz,
      '2099-02-05T13:00:00Z'::timestamptz, NULL::uuid, 1
    ),
    (
      '6cbca000-0000-4000-8000-000000000002'::uuid,
      '6cbcb000-0000-4000-8000-000000000002'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-02-06T12:00:00Z'::timestamptz,
      '2099-02-06T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000001'::uuid, 2
    ),
    (
      '6cbca000-0000-4000-8000-000000000003'::uuid,
      '6cbcb000-0000-4000-8000-000000000003'::uuid,
      '6cbc1000-0000-4000-8000-000000000002'::uuid,
      '2099-02-07T12:00:00Z'::timestamptz,
      '2099-02-07T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000001'::uuid, 2
    ),
    (
      '6cbca000-0000-4000-8000-000000000004'::uuid,
      '6cbcb000-0000-4000-8000-000000000004'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-03-05T12:00:00Z'::timestamptz,
      '2099-03-05T13:00:00Z'::timestamptz, NULL::uuid, 1
    ),
    (
      '6cbca000-0000-4000-8000-000000000005'::uuid,
      '6cbcb000-0000-4000-8000-000000000005'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-03-06T12:00:00Z'::timestamptz,
      '2099-03-06T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000004'::uuid, 2
    ),
    (
      '6cbca000-0000-4000-8000-000000000006'::uuid,
      '6cbcb000-0000-4000-8000-000000000006'::uuid,
      '6cbc1000-0000-4000-8000-000000000002'::uuid,
      '2099-04-08T12:00:00Z'::timestamptz,
      '2099-04-08T13:00:00Z'::timestamptz, NULL::uuid, 1
    ),
    (
      '6cbca000-0000-4000-8000-000000000007'::uuid,
      '6cbcb000-0000-4000-8000-000000000007'::uuid,
      '6cbc1000-0000-4000-8000-000000000002'::uuid,
      '2099-04-09T12:00:00Z'::timestamptz,
      '2099-04-09T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000006'::uuid, 2
    )
), reports AS (
  SELECT
    snapshot.*,
    jsonb_build_object(
      'report_id', 'contact_sessions_by_current_city_two_periods',
      'report_version', 1,
      'metric_id', 'contact_sessions',
      'metric_version', 1,
      'dimension', 'current_city',
      'view_mode', 'current',
      'region_granularity', 'city',
      'query_fingerprint',
        'management-report:contact_sessions_by_current_city_two_periods:v1',
      'privacy_policy', 'management_current_city_contact_session_privacy_v1',
      'source_scope', 'backend_accepted_active_contacts_current_revision',
      'project_id', '6cbc3000-0000-4000-8000-000000000001',
      'periods', app_private.resolve_management_report_periods_v1(
        'UTC', snapshot.data_cutoff_utc
      ),
      'data_cutoff_utc', to_char(
        snapshot.data_cutoff_utc AT TIME ZONE 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'
      ),
      'source_change_sequence', snapshot.source_change_sequence,
      'target_context',
        app_private.resolve_management_current_city_target_context_v1(
          snapshot.data_cutoff_utc
        ),
      'result_status', 'completed',
      'cells', jsonb_build_array(
        jsonb_build_object(
          'period_key', 'previous', 'city_id', 'fixture-6cbc-city',
          'cell_order', 0, 'value_count', 10, 'privacy_status', 'displayed'
        ),
        jsonb_build_object(
          'period_key', 'current', 'city_id', 'fixture-6cbc-city',
          'cell_order', 1, 'value_count', 10, 'privacy_status', 'displayed'
        )
      )
    ) AS protected_report
  FROM snapshots AS snapshot
)
SELECT set_config('session_replication_role', 'replica', true);

WITH snapshots(
  snapshot_id, release_request_id, created_by_app_user_id,
  data_cutoff_utc, released_at_utc, previous_snapshot_id, source_change_sequence
) AS (
  VALUES
    ('6cbca000-0000-4000-8000-000000000001'::uuid,
      '6cbcb000-0000-4000-8000-000000000001'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-02-05T12:00:00Z'::timestamptz, '2099-02-05T13:00:00Z'::timestamptz,
      NULL::uuid, 1),
    ('6cbca000-0000-4000-8000-000000000002'::uuid,
      '6cbcb000-0000-4000-8000-000000000002'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-02-06T12:00:00Z'::timestamptz, '2099-02-06T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000001'::uuid, 2),
    ('6cbca000-0000-4000-8000-000000000003'::uuid,
      '6cbcb000-0000-4000-8000-000000000003'::uuid,
      '6cbc1000-0000-4000-8000-000000000002'::uuid,
      '2099-02-07T12:00:00Z'::timestamptz, '2099-02-07T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000001'::uuid, 2),
    ('6cbca000-0000-4000-8000-000000000004'::uuid,
      '6cbcb000-0000-4000-8000-000000000004'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-03-05T12:00:00Z'::timestamptz, '2099-03-05T13:00:00Z'::timestamptz,
      NULL::uuid, 1),
    ('6cbca000-0000-4000-8000-000000000005'::uuid,
      '6cbcb000-0000-4000-8000-000000000005'::uuid,
      '6cbc1000-0000-4000-8000-000000000001'::uuid,
      '2099-03-06T12:00:00Z'::timestamptz, '2099-03-06T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000004'::uuid, 2),
    ('6cbca000-0000-4000-8000-000000000006'::uuid,
      '6cbcb000-0000-4000-8000-000000000006'::uuid,
      '6cbc1000-0000-4000-8000-000000000002'::uuid,
      '2099-04-08T12:00:00Z'::timestamptz, '2099-04-08T13:00:00Z'::timestamptz,
      NULL::uuid, 1),
    ('6cbca000-0000-4000-8000-000000000007'::uuid,
      '6cbcb000-0000-4000-8000-000000000007'::uuid,
      '6cbc1000-0000-4000-8000-000000000002'::uuid,
      '2099-04-09T12:00:00Z'::timestamptz, '2099-04-09T13:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000006'::uuid, 2)
), reports AS (
  SELECT
    snapshot.*,
    jsonb_build_object(
      'report_id', 'contact_sessions_by_current_city_two_periods',
      'report_version', 1, 'metric_id', 'contact_sessions',
      'metric_version', 1, 'dimension', 'current_city',
      'view_mode', 'current', 'region_granularity', 'city',
      'query_fingerprint',
        'management-report:contact_sessions_by_current_city_two_periods:v1',
      'privacy_policy', 'management_current_city_contact_session_privacy_v1',
      'source_scope', 'backend_accepted_active_contacts_current_revision',
      'project_id', '6cbc3000-0000-4000-8000-000000000001',
      'periods', app_private.resolve_management_report_periods_v1(
        'UTC', snapshot.data_cutoff_utc
      ),
      'data_cutoff_utc', to_char(snapshot.data_cutoff_utc AT TIME ZONE 'UTC',
        'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'source_change_sequence', snapshot.source_change_sequence,
      'target_context',
        app_private.resolve_management_current_city_target_context_v1(
          snapshot.data_cutoff_utc
        ),
      'result_status', 'completed',
      'cells', jsonb_build_array(
        jsonb_build_object('period_key', 'previous', 'city_id', 'fixture-6cbc-city',
          'cell_order', 0, 'value_count', 10, 'privacy_status', 'displayed'),
        jsonb_build_object('period_key', 'current', 'city_id', 'fixture-6cbc-city',
          'cell_order', 1, 'value_count', 10, 'privacy_status', 'displayed')
      )
    ) AS protected_report
  FROM snapshots AS snapshot
)
INSERT INTO app_private.management_report_snapshots (
  snapshot_id, release_request_id, created_by_app_user_id, project_id,
  release_lineage_id, report_id, report_version, query_fingerprint,
  reporting_time_zone, data_cutoff_utc, released_at_utc,
  previous_snapshot_id, source_change_sequence, protected_report
)
SELECT
  snapshot_id, release_request_id, created_by_app_user_id,
  '6cbc3000-0000-4000-8000-000000000001'::uuid,
  'management-region-report:contact_sessions_by_current_city_two_periods',
  'contact_sessions_by_current_city_two_periods', 1,
  'management-report:contact_sessions_by_current_city_two_periods:v1', 'UTC',
  data_cutoff_utc, released_at_utc, previous_snapshot_id,
  source_change_sequence, protected_report
FROM reports;

-- The approved 6AO attempts are enough for the trusted-provenance helper;
-- their result documents stay value-free because this is a concurrency seam.
INSERT INTO app_private.management_report_release_request_claims (
  release_request_id, release_family_id
)
SELECT format('6cbcb000-0000-4000-8000-00000000000%s', n)::uuid,
  'current_city_management_report_snapshot_release'
FROM generate_series(1, 7) AS row(n);

INSERT INTO app_private.management_current_city_report_release_attempts (
  release_request_id, requested_by_app_user_id,
  organization_workspace_id, organization_membership_id,
  project_membership_id, capability_grant_id, capability_id,
  authorization_reference_at_utc, project_id,
  reporting_time_zone_version_number, reporting_time_zone,
  reporting_time_zone_effective_from_utc, data_cutoff_utc,
  release_lineage_id, report_id, report_version, query_fingerprint,
  target_tree_version, target_content_fingerprint,
  compared_snapshot_id, released_snapshot_id,
  result_status, reason_codes, result_document
)
SELECT
  snapshot.release_request_id,
  CASE WHEN snapshot.release_request_id IN (
    '6cbcb000-0000-4000-8000-000000000003'::uuid,
    '6cbcb000-0000-4000-8000-000000000006'::uuid,
    '6cbcb000-0000-4000-8000-000000000007'::uuid
  ) THEN '6cbc1000-0000-4000-8000-000000000002'::uuid
  ELSE '6cbc1000-0000-4000-8000-000000000001'::uuid END,
  '6cbc2000-0000-4000-8000-000000000001'::uuid,
  CASE WHEN snapshot.release_request_id IN (
    '6cbcb000-0000-4000-8000-000000000003'::uuid,
    '6cbcb000-0000-4000-8000-000000000006'::uuid,
    '6cbcb000-0000-4000-8000-000000000007'::uuid
  ) THEN '6cbc4000-0000-4000-8000-000000000002'::uuid
  ELSE '6cbc4000-0000-4000-8000-000000000001'::uuid END,
  CASE WHEN snapshot.release_request_id IN (
    '6cbcb000-0000-4000-8000-000000000003'::uuid,
    '6cbcb000-0000-4000-8000-000000000006'::uuid,
    '6cbcb000-0000-4000-8000-000000000007'::uuid
  ) THEN '6cbc5000-0000-4000-8000-000000000002'::uuid
  ELSE '6cbc5000-0000-4000-8000-000000000001'::uuid END,
  CASE WHEN snapshot.release_request_id IN (
    '6cbcb000-0000-4000-8000-000000000003'::uuid,
    '6cbcb000-0000-4000-8000-000000000006'::uuid,
    '6cbcb000-0000-4000-8000-000000000007'::uuid
  ) THEN '6cbc6000-0000-4000-8000-000000000002'::uuid
  ELSE '6cbc6000-0000-4000-8000-000000000001'::uuid END,
  'release_management_reports', snapshot.data_cutoff_utc,
  '6cbc3000-0000-4000-8000-000000000001'::uuid, 1, 'UTC',
  '2025-01-01T00:00:00Z', snapshot.data_cutoff_utc,
  'management-region-report:contact_sessions_by_current_city_two_periods',
  'contact_sessions_by_current_city_two_periods', 1,
  'management-report:contact_sessions_by_current_city_two_periods:v1',
  'fixture-6cb-concurrency-v1',
  (SELECT content_fingerprint
   FROM app_data.canonical_region_tree_releases
   WHERE tree_version = 'fixture-6cb-concurrency-v1'),
  snapshot.previous_snapshot_id, snapshot.snapshot_id,
  CASE WHEN snapshot.previous_snapshot_id IS NULL THEN 'approved_baseline'
    ELSE 'approved' END,
  '[]'::jsonb, '{}'::jsonb
FROM (
  VALUES
    ('6cbcb000-0000-4000-8000-000000000001'::uuid,
      '2099-02-05T12:00:00Z'::timestamptz, NULL::uuid,
      '6cbca000-0000-4000-8000-000000000001'::uuid),
    ('6cbcb000-0000-4000-8000-000000000002'::uuid,
      '2099-02-06T12:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000001'::uuid,
      '6cbca000-0000-4000-8000-000000000002'::uuid),
    ('6cbcb000-0000-4000-8000-000000000003'::uuid,
      '2099-02-07T12:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000001'::uuid,
      '6cbca000-0000-4000-8000-000000000003'::uuid),
    ('6cbcb000-0000-4000-8000-000000000004'::uuid,
      '2099-03-05T12:00:00Z'::timestamptz, NULL::uuid,
      '6cbca000-0000-4000-8000-000000000004'::uuid),
    ('6cbcb000-0000-4000-8000-000000000005'::uuid,
      '2099-03-06T12:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000004'::uuid,
      '6cbca000-0000-4000-8000-000000000005'::uuid),
    ('6cbcb000-0000-4000-8000-000000000006'::uuid,
      '2099-04-08T12:00:00Z'::timestamptz, NULL::uuid,
      '6cbca000-0000-4000-8000-000000000006'::uuid),
    ('6cbcb000-0000-4000-8000-000000000007'::uuid,
      '2099-04-09T12:00:00Z'::timestamptz,
      '6cbca000-0000-4000-8000-000000000006'::uuid,
      '6cbca000-0000-4000-8000-000000000007'::uuid)
) AS snapshot(release_request_id, data_cutoff_utc,
  previous_snapshot_id, snapshot_id);

SELECT set_config('session_replication_role', 'origin', true);
COMMIT;
SQL

race_first_output="${temporary_directory}/race-first.out"
race_second_output="${temporary_directory}/race-second.out"
race_ready_lock='6cb-concurrency-race-ready'

echo '验证同一 active head 的两个 replacement 请求只提交一个。'
start_holder "${race_ready_lock}" "${race_first_output}" "
  BEGIN;
  SELECT pg_advisory_lock(hashtextextended('${lineage_lock_name}', 0));
  SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
    '6cbcd000-0000-4000-8000-000000000001'::uuid,
    '${replacement_user_one}'::uuid, '${replacement_project}'::uuid,
    '6cbca000-0000-4000-8000-000000000001'::uuid,
    '6cbca000-0000-4000-8000-000000000002'::uuid, 'contact_revision'
  );
"
race_first_pid=${holder_pid}

PGAPPNAME="${waiter_application}" run_psql_background --quiet --command="
  SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
    '6cbcd000-0000-4000-8000-000000000002'::uuid,
    '${replacement_user_two}'::uuid, '${replacement_project}'::uuid,
    '6cbca000-0000-4000-8000-000000000001'::uuid,
    '6cbca000-0000-4000-8000-000000000003'::uuid, 'late_accepted_data'
  );
" >"${race_second_output}" 2>&1 &
race_second_pid=$!
child_pids+=("${race_second_pid}")
wait_for_holder_waiter "${lineage_lock_name}" "${race_second_pid}" "${race_second_output}"
release_holder "${race_ready_lock}" "SELECT pg_advisory_unlock(hashtextextended('${lineage_lock_name}', 0));"

race_first_status=0
race_second_status=0
wait "${race_first_pid}" || race_first_status=$?
wait "${race_second_pid}" || race_second_status=$?
child_pids=()
if [[ "${race_first_status}" -ne 0 || "${race_second_status}" -eq 0 ]]; then
  echo "同一 current-city active head 并发 replacement 结果错误：first=${race_first_status}, second=${race_second_status}" >&2
  sed -n '1,160p' "${race_first_output}" >&2
  sed -n '1,160p' "${race_second_output}" >&2
  exit 1
fi
if ! grep -Eqi 'active head|stale|already.*replacement' "${race_second_output}"; then
  echo '第二个 current-city replacement 没有以 stale active head 失败关闭。' >&2
  sed -n '1,160p' "${race_second_output}" >&2
  exit 1
fi

race_state="$(run_psql --tuples-only --no-align --field-separator='|' --command="
  SELECT count(*)::text,
    count(*) FILTER (WHERE replacement_request_id =
      '6cbcd000-0000-4000-8000-000000000001'::uuid)::text,
    count(*) FILTER (WHERE replacement_request_id =
      '6cbcd000-0000-4000-8000-000000000002'::uuid)::text,
    count(*) FILTER (WHERE superseded_snapshot_id =
      '6cbca000-0000-4000-8000-000000000001'::uuid
      AND replacement_snapshot_id = '6cbca000-0000-4000-8000-000000000002'::uuid)::text
  FROM app_private.management_current_city_report_snapshot_replacements
  WHERE project_id = '${replacement_project}'::uuid;
" | tr -d '[:space:]')"
if [[ "${race_state}" != '1|1|0|1' ]]; then
  echo "current-city active head 并发 replacement 不变量失败：${race_state}" >&2
  exit 1
fi

echo '验证 replacement-first：登记完成后撤权仍能按锁顺序提交。'
replacement_first_output="${temporary_directory}/replacement-first.out"
replacement_revoke_output="${temporary_directory}/replacement-revoke.out"
replacement_ready_lock='6cb-concurrency-replacement-first-ready'
replacement_lineage_two="${lineage_lock_name}"

start_holder "${replacement_ready_lock}" "${replacement_first_output}" "
  BEGIN;
  SELECT pg_advisory_lock(hashtextextended('${replacement_lineage_two}', 0));
  SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
    '6cbcd000-0000-4000-8000-000000000004'::uuid,
    '${replacement_user_one}'::uuid, '${replacement_project}'::uuid,
    '6cbca000-0000-4000-8000-000000000004'::uuid,
    '6cbca000-0000-4000-8000-000000000005'::uuid, 'contact_revision'
  );
"
replacement_first_pid=${holder_pid}

PGAPPNAME="${waiter_application}" run_psql_background --quiet --command="
  BEGIN;
  SELECT pg_advisory_xact_lock(hashtextextended('${organization_lock_one}', 0));
  SELECT pg_advisory_xact_lock(hashtextextended('${project_lock_one}', 0));
  SELECT pg_advisory_xact_lock(hashtextextended('${capability_lock_one}', 0));
  UPDATE app_data.management_report_capability_grants
  SET inactive_from_utc = clock_timestamp()
  WHERE capability_grant_id = '${replacement_capability_one}'::uuid;
  COMMIT;
" >"${replacement_revoke_output}" 2>&1 &
replacement_revoke_pid=$!
child_pids+=("${replacement_revoke_pid}")
wait_for_holder_waiter "${organization_lock_one}" "${replacement_revoke_pid}" "${replacement_revoke_output}"
release_holder "${replacement_ready_lock}" "SELECT pg_advisory_unlock(hashtextextended('${replacement_lineage_two}', 0));"

replacement_first_status=0
replacement_revoke_status=0
wait "${replacement_first_pid}" || replacement_first_status=$?
wait "${replacement_revoke_pid}" || replacement_revoke_status=$?
child_pids=()
if [[ "${replacement_first_status}" -ne 0 || "${replacement_revoke_status}" -ne 0 ]]; then
  echo "current-city replacement-first 锁顺序失败：replacement=${replacement_first_status}, revoke=${replacement_revoke_status}" >&2
  sed -n '1,160p' "${replacement_first_output}" >&2
  sed -n '1,160p' "${replacement_revoke_output}" >&2
  exit 1
fi

replacement_first_state="$(run_psql --tuples-only --no-align --field-separator='|' --command="
  SELECT
    (SELECT count(*) FROM app_private.management_current_city_report_snapshot_replacements
      WHERE superseded_snapshot_id = '6cbca000-0000-4000-8000-000000000004'::uuid),
    (SELECT CASE WHEN inactive_from_utc IS NULL THEN 0 ELSE 1 END
      FROM app_data.management_report_capability_grants
      WHERE capability_grant_id = '${replacement_capability_one}'::uuid);
" | tr -d '[:space:]')"
if [[ "${replacement_first_state}" != '1|1' ]]; then
  echo "current-city replacement-first 最终状态错误：${replacement_first_state}" >&2
  exit 1
fi

echo '验证 revoke-first：提交撤权后 replacement 必须 fail closed。'
revoke_first_output="${temporary_directory}/revoke-first.out"
revoke_replacement_output="${temporary_directory}/revoke-replacement.out"
revoke_ready_lock='6cb-concurrency-revoke-first-ready'

start_holder "${revoke_ready_lock}" "${revoke_first_output}" "
  BEGIN;
  SELECT pg_advisory_xact_lock(hashtextextended('${organization_lock_two}', 0));
  SELECT pg_advisory_xact_lock(hashtextextended('${project_lock_two}', 0));
  SELECT pg_advisory_xact_lock(hashtextextended('${capability_lock_two}', 0));
  UPDATE app_data.management_report_capability_grants
  SET inactive_from_utc = clock_timestamp()
  WHERE capability_grant_id = '${replacement_capability_two}'::uuid;
"
revoke_first_pid=${holder_pid}

PGAPPNAME="${waiter_application}" run_psql_background --quiet --command="
  SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
    '6cbcd000-0000-4000-8000-000000000006'::uuid,
    '${replacement_user_two}'::uuid, '${replacement_project}'::uuid,
    '6cbca000-0000-4000-8000-000000000006'::uuid,
    '6cbca000-0000-4000-8000-000000000007'::uuid, 'late_accepted_data'
  );
" >"${revoke_replacement_output}" 2>&1 &
revoke_replacement_pid=$!
child_pids+=("${revoke_replacement_pid}")
wait_for_holder_waiter "${organization_lock_two}" "${revoke_replacement_pid}" "${revoke_replacement_output}"
release_holder "${revoke_ready_lock}"

revoke_first_status=0
revoke_replacement_status=0
wait "${revoke_first_pid}" || revoke_first_status=$?
wait "${revoke_replacement_pid}" || revoke_replacement_status=$?
child_pids=()
if [[ "${revoke_first_status}" -ne 0 || "${revoke_replacement_status}" -eq 0 ]]; then
  echo "current-city revoke-first 锁顺序失败：revoke=${revoke_first_status}, replacement=${revoke_replacement_status}" >&2
  sed -n '1,160p' "${revoke_first_output}" >&2
  sed -n '1,160p' "${revoke_replacement_output}" >&2
  exit 1
fi
if ! grep -Eqi 'authorization forbidden|authorization.*denied|capability' "${revoke_replacement_output}"; then
  echo '撤权先提交后 current-city replacement 没有 fail closed。' >&2
  sed -n '1,160p' "${revoke_replacement_output}" >&2
  exit 1
fi

revoke_first_state="$(run_psql --tuples-only --no-align --field-separator='|' --command="
  SELECT
    (SELECT count(*) FROM app_private.management_current_city_report_snapshot_replacements
      WHERE superseded_snapshot_id = '6cbca000-0000-4000-8000-000000000006'::uuid),
    (SELECT CASE WHEN inactive_from_utc IS NULL THEN 0 ELSE 1 END
      FROM app_data.management_report_capability_grants
      WHERE capability_grant_id = '${replacement_capability_two}'::uuid);
" | tr -d '[:space:]')"
if [[ "${revoke_first_state}" != '0|1' ]]; then
  echo "current-city revoke-first 最终状态错误：${revoke_first_state}" >&2
  exit 1
fi

echo '为两个 actor 追加新的 synthetic capability，验证 release↔replacement request UUID 双向互斥。'
run_psql --quiet --command="
  INSERT INTO app_data.management_report_capability_grants (
    capability_grant_id, project_membership_id, capability_id,
    active_from_utc, inactive_from_utc
  ) VALUES
    (
      '6cbc6000-0000-4000-8000-000000000003'::uuid,
      '6cbc5000-0000-4000-8000-000000000002'::uuid,
      'release_management_reports', clock_timestamp(), NULL
    ),
    (
      '6cbc6000-0000-4000-8000-000000000004'::uuid,
      '6cbc5000-0000-4000-8000-000000000001'::uuid,
      'release_management_reports', clock_timestamp(), NULL
    );
"

release_claim_request='6cbcd000-0000-4000-8000-000000000008'
release_claim_lock="management-report-release-request:${release_claim_request}"
release_claim_ready='6cb-concurrency-release-claim-first-ready'
release_claim_first_output="${temporary_directory}/release-claim-first.out"
release_claim_replacement_output="${temporary_directory}/release-claim-replacement.out"

echo '验证 release-first：replacement 等待同一 request lock 后失败关闭。'
start_holder "${release_claim_ready}" "${release_claim_first_output}" "
  BEGIN;
  SELECT pg_advisory_xact_lock(hashtextextended('${release_claim_lock}', 0));
  SELECT app_private.release_management_current_city_report_snapshot_v1(
    '${release_claim_request}'::uuid,
    '${replacement_user_two}'::uuid, '${replacement_project}'::uuid,
    'contact_sessions_by_current_city_two_periods', 1
  );
"
release_claim_first_pid=${holder_pid}

PGAPPNAME="${waiter_application}" run_psql_background --quiet --command="
  SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
    '${release_claim_request}'::uuid,
    '${replacement_user_one}'::uuid, '${replacement_project}'::uuid,
    '6cbca000-0000-4000-8000-000000000006'::uuid,
    '6cbca000-0000-4000-8000-000000000007'::uuid,
    'late_accepted_data'
  );
" >"${release_claim_replacement_output}" 2>&1 &
release_claim_replacement_pid=$!
child_pids+=("${release_claim_replacement_pid}")
wait_for_holder_waiter \
  "${release_claim_lock}" "${release_claim_replacement_pid}" \
  "${release_claim_replacement_output}"
release_holder "${release_claim_ready}"

release_claim_first_status=0
release_claim_replacement_status=0
wait "${release_claim_first_pid}" || release_claim_first_status=$?
wait "${release_claim_replacement_pid}" || release_claim_replacement_status=$?
child_pids=()
if [[ "${release_claim_first_status}" -ne 0 \
  || "${release_claim_replacement_status}" -eq 0 ]]; then
  echo "release-first request claim 互斥失败：release=${release_claim_first_status}, replacement=${release_claim_replacement_status}" >&2
  sed -n '1,160p' "${release_claim_first_output}" >&2
  sed -n '1,160p' "${release_claim_replacement_output}" >&2
  exit 1
fi
if ! grep -Eqi 'already used by another report contract|request id.*another' \
  "${release_claim_replacement_output}"; then
  echo 'release-first 的 replacement 没有因 family claim 失败。' >&2
  sed -n '1,160p' "${release_claim_replacement_output}" >&2
  exit 1
fi

release_claim_state="$(run_psql --tuples-only --no-align --field-separator='|' --command="
  SELECT claim.release_family_id,
    (SELECT count(*)
      FROM app_private.management_current_city_report_release_attempts
      WHERE release_request_id = '${release_claim_request}'::uuid),
    (SELECT count(*)
      FROM app_private.management_current_city_report_snapshot_replacements
      WHERE replacement_request_id = '${release_claim_request}'::uuid)
  FROM app_private.management_report_release_request_claims AS claim
  WHERE claim.release_request_id = '${release_claim_request}'::uuid;
" | tr -d '[:space:]')"
if [[ "${release_claim_state}" != \
  'current_city_management_report_snapshot_release|1|0' ]]; then
  echo "release-first request claim 最终状态错误：${release_claim_state}" >&2
  exit 1
fi

replacement_claim_request='6cbcd000-0000-4000-8000-000000000009'
replacement_claim_lock="management-report-release-request:${replacement_claim_request}"
replacement_claim_ready='6cb-concurrency-replacement-claim-first-ready'
replacement_claim_first_output="${temporary_directory}/replacement-claim-first.out"
replacement_claim_release_output="${temporary_directory}/replacement-claim-release.out"

echo '验证 replacement-first：release 等待同一 request lock 后失败关闭。'
start_holder "${replacement_claim_ready}" "${replacement_claim_first_output}" "
  BEGIN;
  SELECT pg_advisory_xact_lock(
    hashtextextended('${replacement_claim_lock}', 0)
  );
  SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
    '${replacement_claim_request}'::uuid,
    '${replacement_user_one}'::uuid, '${replacement_project}'::uuid,
    '6cbca000-0000-4000-8000-000000000006'::uuid,
    '6cbca000-0000-4000-8000-000000000007'::uuid,
    'late_accepted_data'
  );
"
replacement_claim_first_pid=${holder_pid}

PGAPPNAME="${waiter_application}" run_psql_background --quiet --command="
  SELECT app_private.release_management_current_city_report_snapshot_v1(
    '${replacement_claim_request}'::uuid,
    '${replacement_user_two}'::uuid, '${replacement_project}'::uuid,
    'contact_sessions_by_current_city_two_periods', 1
  );
" >"${replacement_claim_release_output}" 2>&1 &
replacement_claim_release_pid=$!
child_pids+=("${replacement_claim_release_pid}")
wait_for_holder_waiter \
  "${replacement_claim_lock}" "${replacement_claim_release_pid}" \
  "${replacement_claim_release_output}"
release_holder "${replacement_claim_ready}"

replacement_claim_first_status=0
replacement_claim_release_status=0
wait "${replacement_claim_first_pid}" || replacement_claim_first_status=$?
wait "${replacement_claim_release_pid}" || replacement_claim_release_status=$?
child_pids=()
if [[ "${replacement_claim_first_status}" -ne 0 \
  || "${replacement_claim_release_status}" -eq 0 ]]; then
  echo "replacement-first request claim 互斥失败：replacement=${replacement_claim_first_status}, release=${replacement_claim_release_status}" >&2
  sed -n '1,160p' "${replacement_claim_first_output}" >&2
  sed -n '1,160p' "${replacement_claim_release_output}" >&2
  exit 1
fi
if ! grep -Eqi 'already used by another report contract|request id.*another' \
  "${replacement_claim_release_output}"; then
  echo 'replacement-first 的 release 没有因 family claim 失败。' >&2
  sed -n '1,160p' "${replacement_claim_release_output}" >&2
  exit 1
fi

replacement_claim_state="$(run_psql --tuples-only --no-align --field-separator='|' --command="
  SELECT claim.release_family_id,
    (SELECT count(*)
      FROM app_private.management_current_city_report_release_attempts
      WHERE release_request_id = '${replacement_claim_request}'::uuid),
    (SELECT count(*)
      FROM app_private.management_current_city_report_snapshot_replacements
      WHERE replacement_request_id = '${replacement_claim_request}'::uuid)
  FROM app_private.management_report_release_request_claims AS claim
  WHERE claim.release_request_id = '${replacement_claim_request}'::uuid;
" | tr -d '[:space:]')"
if [[ "${replacement_claim_state}" != \
  'current_city_management_report_snapshot_replacement|0|1' ]]; then
  echo "replacement-first request claim 最终状态错误：${replacement_claim_state}" >&2
  exit 1
fi

echo '6CB current-city replacement concurrency check passed: same-head, replacement/revocation and release/replacement request-claim ordering hold.'
