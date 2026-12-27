#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "${script_dir}/.." && pwd)"
postgres_image="${POSTGRES_TEST_IMAGE:-postgres:16}"
backend_image="${BACKEND_POSTGRES_TEST_IMAGE:-node:24-bookworm}"
container_name="${POSTGRES_TEST_CONTAINER:-tongxingzhe-postgres-test-$$}"
upgrade_container_name="${container_name}-upgrade"
restore_container_name="${container_name}-restore"
adapter_container_name="${container_name}-adapter"
adapter_build_container_name="${container_name}-adapter-build"
keep_failed_container="${KEEP_POSTGRES_TEST_CONTAINER:-0}"
test_database='tongxingzhe_test'
restore_database='tongxingzhe_restore'
database_url="postgresql://postgres:postgres@127.0.0.1:5432/${test_database}"

if ! command -v docker >/dev/null 2>&1; then
  echo "找不到 docker。请先安装并启动 Docker Desktop 或 Docker Engine。" >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "Docker 已安装，但 daemon 不可用。请启动 Docker 后重试。" >&2
  exit 1
fi

for name in "${container_name}" "${upgrade_container_name}" "${restore_container_name}" \
  "${adapter_container_name}" "${adapter_build_container_name}"; do
  if docker container inspect "${name}" >/dev/null 2>&1; then
    echo "容器名已存在，测试没有开始：${name}" >&2
    exit 1
  fi
done

run_directory="$(mktemp -d "${TMPDIR:-/tmp}/tongxingzhe-postgres-test.XXXXXX")"
export POSTGRES_TEST_DOCKER_LABEL="io.tongxingzhe.postgres-test.run=${run_directory##*/}"
adapter_work_volume="${run_directory##*/}-adapter"
upgrade_pid=''
suite_pid=''
cancelled=0

cleanup() {
  local status=$? cleanup_failed=0 ids id name pid volumes volume
  local active_pids
  trap - EXIT
  trap '' INT TERM

  # The two workers have their own process groups. Stop their Docker clients
  # and let the historical worker reap its legacy image before removing ours.
  active_pids="$(jobs -pr; jobs -ps)"
  for pid in ${active_pids}; do
    kill -TERM -- "-${pid}" 2>/dev/null || true
    kill -CONT -- "-${pid}" 2>/dev/null || true
  done
  for pid in "${upgrade_pid}" "${suite_pid}"; do
    if [[ -n "${pid}" ]]; then
      wait "${pid}" 2>/dev/null || true
    fi
  done

  if ids="$(docker container ls --all --quiet --filter "label=${POSTGRES_TEST_DOCKER_LABEL}")"; then
    for id in ${ids}; do
      # A stopped --rm PostgreSQL container may already be gone.
      name="$(docker container inspect --format '{{.Name}}' "${id}" 2>/dev/null)" || continue
      name="${name#/}"
      if [[ "${status}" -ne 0 && "${cancelled}" -eq 0 && "${keep_failed_container}" == '1' ]] &&
        [[ "${name}" == "${container_name}" || "${name}" == "${upgrade_container_name}" || "${name}" == "${restore_container_name}" ]]; then
        echo "测试失败，保留 PostgreSQL 容器：${name}" >&2
        echo "查看日志：docker logs ${name}" >&2
        echo "完成检查后删除：docker rm --force --volumes ${name}" >&2
      elif docker rm --force --volumes "${id}" >/dev/null; then
        echo "已删除测试容器及匿名 volumes：${name}"
      else
        echo "未能确认删除测试容器及匿名 volumes：${name}" >&2
        cleanup_failed=1
      fi
    done
  else
    echo '无法核对本次 PostgreSQL 测试的容器。' >&2
    cleanup_failed=1
  fi
  if volumes="$(docker volume ls --quiet --filter "label=${POSTGRES_TEST_DOCKER_LABEL}")"; then
    for volume in ${volumes}; do
      if docker volume rm "${volume}" >/dev/null; then
        echo "已删除适配器工作 volume：${volume}"
      else
        cleanup_failed=1
      fi
    done
  else
    echo '无法核对本次 PostgreSQL 测试的工作 volumes。' >&2
    cleanup_failed=1
  fi
  rm -rf -- "${run_directory}" || cleanup_failed=1
  if [[ "${status}" -eq 0 && "${cleanup_failed}" -eq 1 ]]; then
    status=1
  fi
  exit "${status}"
}
trap cleanup EXIT
trap 'cancelled=1; exit 130' INT
trap 'cancelled=1; exit 143' TERM

start_postgres() {
  local name="$1" database="$2"
  shift 2
  local health_status attempt

  echo "启动临时 PostgreSQL 容器：${name}（${postgres_image}）"
  docker run --detach --rm --name "${name}" --label "${POSTGRES_TEST_DOCKER_LABEL}" "$@" \
    --env POSTGRES_USER=postgres \
    --env POSTGRES_PASSWORD=postgres \
    --env POSTGRES_DB="${database}" \
    --health-cmd="pg_isready -h 127.0.0.1 -U postgres -d ${database}" \
    --health-interval=1s --health-timeout=5s --health-retries=30 \
    "${postgres_image}" >/dev/null
  for attempt in {1..45}; do
    health_status="$(docker container inspect --format '{{.State.Health.Status}}' "${name}")"
    case "${health_status}" in
      healthy) return ;;
      unhealthy) break ;;
    esac
    sleep 1
  done
  echo "PostgreSQL 容器未通过健康检查：${name}（${health_status}）" >&2
  docker logs "${name}" >&2
  return 1
}

copy_database_workspace() {
  local name="$1"
  docker exec "${name}" mkdir -p /workspace/backend /workspace/tool
  docker cp "${repository_root}/backend/database" "${name}:/workspace/backend/database"
}

run_sql_files() {
  local target_container="$1"
  local database_name="$2"
  local container_directory="$3"
  local file_pattern="$4"
  local label="$5"

  # Keep a fresh psql session per file. Batch the Docker calls, not the SQL
  # sessions, so roles, psql variables, and transactions stay file-scoped.
  docker exec -i --workdir /workspace "${target_container}" \
    bash -s -- "${database_name}" "${container_directory}" "${file_pattern}" "${label}" <<'SQL_SUITE'
set -euo pipefail
database_name="$1"
directory="$2"
pattern="$3"
label="$4"
files="$(find "${directory}" -maxdepth 1 -type f -name "${pattern}" -print | LC_ALL=C sort)"
if [[ -z "${files}" ]]; then
  echo "没有找到 ${label} 文件：${directory}/${pattern}" >&2
  exit 1
fi
while IFS= read -r file; do
  echo "${label}：${file##*/}"
  psql -U postgres -d "${database_name}" --no-psqlrc --set=ON_ERROR_STOP=1 --file="${file}" </dev/null >/dev/null
done <<< "${files}"
SQL_SUITE
}

run_schema_suite() {
  trap - EXIT INT TERM
  echo '第一次执行 migration：从空库建立全部 schema。'
  docker exec --env DATABASE_URL="${database_url}" "${container_name}" bash /workspace/tool/postgres_migrate.sh

  echo '第二次执行 migration：验证历史 checksum，禁止重复执行。'
  docker exec --env DATABASE_URL="${database_url}" "${container_name}" bash /workspace/tool/postgres_migrate.sh

  echo '验证 schema、函数与最小权限。'
  run_sql_files \
    "${container_name}" \
    "${test_database}" \
    '/workspace/backend/database/checks' \
    'verify_*.sql' \
    'check'

  echo '运行可回滚 synthetic fixture。'
  run_sql_files \
    "${container_name}" \
    "${test_database}" \
    '/workspace/backend/database/fixtures' \
    '[0-9][0-9][0-9][0-9]_*.sql' \
    'fixture'

  echo '验证 fresh schema 上 hex project UUID 的真实 original-region release 与 exact replay。'
  docker exec "${container_name}" psql -U postgres -d "${test_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 \
    --set=original_region_project_id=f2458ab8-c322-4abc-8def-74bd3f9b34c0 \
    --command='BEGIN;' \
    --file=/workspace/backend/database/fixtures/shared/original_region_report_project_uuid_seed.sql \
    --command='ROLLBACK;'

  echo "用真实 Backend adapter 对账 PostgreSQL（${backend_image}）。"
  # Download dependencies before entering the database's loopback-only network.
  docker volume create --label "${POSTGRES_TEST_DOCKER_LABEL}" "${adapter_work_volume}" >/dev/null
  docker run \
    --name "${adapter_build_container_name}" \
    --label "${POSTGRES_TEST_DOCKER_LABEL}" \
    --mount "type=bind,src=${repository_root},dst=/source,readonly" \
    --mount "type=volume,src=${adapter_work_volume},dst=/work" \
    --workdir /work \
    "${backend_image}" \
    bash -lc \
      'mkdir -p backend/server backend/database/fixtures &&
       cp /source/backend/server/package.json \
          /source/backend/server/package-lock.json \
          /source/backend/server/tsconfig.json \
          backend/server/ &&
       cp -R /source/backend/server/src /source/backend/server/test \
          backend/server/ &&
       cp -R /source/backend/database/fixtures/shared \
          backend/database/fixtures/ &&
       cd backend/server &&
       npm ci --ignore-scripts &&
       npm run build'
  docker run \
    --name "${adapter_container_name}" \
    --label "${POSTGRES_TEST_DOCKER_LABEL}" \
    --network "container:${container_name}" \
    --mount "type=bind,src=${repository_root},dst=/source,readonly" \
    --mount "type=volume,src=${adapter_work_volume},dst=/work" \
    --workdir /work/backend/server \
    --env DATABASE_URL="${database_url}" \
    --env CURRENT_CITY_RUNTIME_FIXTURE=/source/backend/database/fixtures/0059_runtime_authorized_management_current_city_report_snapshot_read.sql \
    --env INTEREST_RUNTIME_FIXTURE=/source/backend/database/fixtures/0064_runtime_authorized_management_interest_report_snapshot_read.sql \
    --env ORIGINAL_REGION_RUNTIME_FIXTURE=/source/backend/database/fixtures/0070_runtime_authorized_management_original_region_report_snapshot_read.sql \
    --env FOLLOW_UP_CONSENT_RATIO_RUNTIME_FIXTURE=/source/backend/database/fixtures/0077_runtime_authorized_management_follow_up_consent_ratio_snapshot_read.sql \
    --env INTEREST_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0065_authorized_management_interest_report_snapshot_directory.sql \
    --env ORIGINAL_REGION_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0071_authorized_management_original_region_report_snapshot_directory.sql \
    --env FOLLOW_UP_CONSENT_RATIO_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0079_runtime_authorized_management_follow_up_consent_ratio_snapshot_directory.sql \
    --env ORGANIZATION_CREATION_FIXTURE=/source/backend/database/fixtures/0084_organization_creation.sql \
    --env OWNER_TRANSFER_FIXTURE=/source/backend/database/fixtures/0086_organization_owner_transfer.sql \
    --env ORGANIZATION_DIRECTED_ACCOUNT_INVITATION_FIXTURE=/source/backend/database/fixtures/0087_organization_directed_account_invitation.sql \
    --env ORGANIZATION_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0089_organization_directory.sql \
    --env ORGANIZATION_DELETION_RECOVERY_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0101_organization_deletion_recovery_directory.sql \
    --env ORGANIZATION_MEMBERSHIP_SELF_LEAVE_FIXTURE=/source/backend/database/fixtures/0090_organization_membership_self_leave.sql \
    --env ORGANIZATION_SHAREABLE_JOIN_LINK_FIXTURE=/source/backend/database/fixtures/0092_organization_shareable_join_link.sql \
    --env ORGANIZATION_SHAREABLE_JOIN_APPLICATION_SUBMIT_FIXTURE=/source/backend/database/fixtures/0093_organization_shareable_join_application_submit.sql \
    --env ORGANIZATION_SHAREABLE_JOIN_APPLICATION_APPROVAL_FIXTURE=/source/backend/database/fixtures/0094_organization_shareable_join_application_approval.sql \
    --env ORGANIZATION_SHAREABLE_JOIN_APPLICATION_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0099_organization_shareable_join_application_directory.sql \
    --env ORGANIZATION_PROJECT_MEMBERSHIP_ASSIGNMENT_FIXTURE=/source/backend/database/fixtures/0096_organization_project_membership_assignment.sql \
    --env ORGANIZATION_DELETION_IDENTITY_BRIDGES_FIXTURE=/source/backend/database/fixtures/0104_organization_deletion_identity_bridges.sql \
    "${backend_image}" \
    bash -lc \
      'node --enable-source-maps --test \
       dist/test/contact-location-evidence.integration.js \
       dist/test/organization-creation.integration.js \
       dist/test/organization-directory.integration.js \
       dist/test/organization-deletion-recovery-directory.integration.js \
       dist/test/organization-directed-account-invitations.integration.js \
       dist/test/organization-membership-self-leave.integration.js \
       dist/test/organization-shareable-join-links.integration.js \
       dist/test/organization-shareable-join-applications.integration.js \
       dist/test/organization-shareable-join-application-directory.integration.js \
       dist/test/organization-owner-transfer.integration.js \
       dist/test/organization-project-membership-assignment.integration.js \
       dist/test/organization-project-membership-assignment-http.integration.js \
       dist/test/organization-deletion-lifecycle.integration.js \
       dist/test/organization-join-project-assignment-http.integration.js \
       dist/test/personal-current-relationship-stage.integration.js \
       dist/test/personal-relationship-stage-change-summary.integration.js \
       dist/test/personal-follow-up-consent-ratio.integration.js \
       dist/test/personal-follow-up-consent-opt-in.integration.js \
       dist/test/personal-target-csv-import.integration.js \
       dist/test/personal-target-pii-export.integration.js \
       dist/test/personal-target-merge-projection.integration.js \
       dist/test/management-current-city-report-snapshots.integration.js \
       dist/test/management-current-city-report-snapshot-directory.integration.js \
       dist/test/management-interest-report-snapshots.integration.js \
       dist/test/management-interest-report-snapshot-directory.integration.js \
       dist/test/management-original-region-report-snapshots.integration.js \
       dist/test/management-original-region-report-snapshot-directory.integration.js \
       dist/test/management-follow-up-consent-ratio-report-snapshots.integration.js \
       dist/test/management-follow-up-consent-ratio-snapshot-directory.integration.js'

  echo '用独立数据库会话验证并发不变量。'
  # Concurrency scripts commit their synthetic rows, and the later pg_dump keeps
  # them. Fixture files run again after restore, so concurrency and rollback
  # fixtures must use non-overlapping synthetic primary-key namespaces.
  for tool_file in "${concurrency_scripts[@]}"; do
    echo "concurrency：${tool_file}"
    docker exec \
      --env DATABASE_URL="${database_url}" \
      "${container_name}" \
      bash "/workspace/tool/${tool_file}"
  done

  echo '确认 migration runner 会拒绝被改写的历史文件。'
  docker exec "${container_name}" bash -lc \
    "mkdir /tmp/edited-migrations && \
     cp /workspace/backend/database/migrations/*.sql /tmp/edited-migrations/ && \
     printf '\n-- synthetic checksum drift\n' >> \
       /tmp/edited-migrations/0001_bootstrap.sql"
  local drift_output
  if drift_output="$(
    docker exec \
      --env DATABASE_URL="${database_url}" \
      --env MIGRATION_DIR=/tmp/edited-migrations \
      "${container_name}" \
      bash /workspace/tool/postgres_migrate.sh 2>&1
  )"; then
    echo 'migration runner 错误接受了被修改的历史文件。' >&2
    exit 1
  fi
  if [[ "${drift_output}" != *'已执行 migration 被修改：0001_bootstrap'* ]]; then
    printf 'migration runner 由于其他原因退出：\n%s\n' "${drift_output}" >&2
    exit 1
  fi
  echo 'checksum 漂移已按预期被拒绝。'

  echo '导出 schema，恢复到没有源 cluster roles 的独立 PostgreSQL 容器。'
  docker exec "${container_name}" pg_dump \
    "${database_url}" \
    --format=custom \
    --schema=app_data \
    --schema=app_private \
    --schema=app_migrations \
    --file=/tmp/tongxingzhe.dump
  docker cp "${container_name}:/tmp/tongxingzhe.dump" "${run_directory}/tongxingzhe.dump"
  start_postgres "${restore_container_name}" "${restore_database}" --network none
  copy_database_workspace "${restore_container_name}"
  docker cp "${script_dir}/postgres_prepare_restore_roles.sh" \
    "${restore_container_name}:/workspace/tool/postgres_prepare_restore_roles.sh"
  docker cp "${run_directory}/tongxingzhe.dump" "${restore_container_name}:/tmp/tongxingzhe.dump"
  docker exec \
    --env DATABASE_URL="postgresql://postgres:postgres@127.0.0.1:5432/${restore_database}" \
    "${restore_container_name}" \
    bash /workspace/tool/postgres_prepare_restore_roles.sh
  docker exec "${restore_container_name}" pg_restore \
    --username=postgres \
    --dbname="${restore_database}" \
    --exit-on-error \
    /tmp/tongxingzhe.dump

  echo '收集恢复库查询统计。'
  # The PG16 archive does not include planner statistics. Refresh them before
  # running the same SQL checks against the restored data.
  docker exec "${restore_container_name}" psql \
    -U postgres -d "${restore_database}" --no-psqlrc --set=ON_ERROR_STOP=1 --command='ANALYZE;'

  run_sql_files \
    "${restore_container_name}" \
    "${restore_database}" \
    '/workspace/backend/database/checks' \
    'verify_*.sql' \
    'restore check'
  run_sql_files \
    "${restore_container_name}" \
    "${restore_database}" \
    '/workspace/backend/database/fixtures' \
    '[0-9][0-9][0-9][0-9]_*.sql' \
    'restore fixture'
  echo '新库、并发及独立恢复验证全部通过。'
}

discovered_scripts="$(find "${script_dir}" -maxdepth 1 -type f -name 'verify_*_concurrency.sh' -print | LC_ALL=C sort)"
if [[ -z "${discovered_scripts}" ]]; then
  echo '没有找到独立会话并发检查脚本。' >&2
  exit 1
fi
concurrency_scripts=()
while IFS= read -r concurrency_script; do
  concurrency_scripts+=("${concurrency_script##*/}")
done <<< "${discovered_scripts}"

start_postgres "${container_name}" "${test_database}" --network none
start_postgres "${upgrade_container_name}" "${test_database}" --network none
for name in "${container_name}" "${upgrade_container_name}"; do
  copy_database_workspace "${name}"
  docker cp "${script_dir}/postgres_migrate.sh" "${name}:/workspace/tool/postgres_migrate.sh"
done
tar -C "${script_dir}" -cf - "${concurrency_scripts[@]}" |
  docker exec -i "${container_name}" tar -xf - -C /workspace/tool

# Historical upgrades use a separate cluster, including separate cluster roles.
# The source suite still runs its concurrency scripts serially before dumping
# their committed synthetic data for the independent restore.
set -m
bash "${script_dir}/verify_postgres_live_upgrades.sh" "${upgrade_container_name}" &
upgrade_pid=$!
(set +m; run_schema_suite) &
suite_pid=$!
set +m

# macOS Bash 3.2 has no wait -n. Reap either completed job so a failure
# stops the other lane even while it is still running.
while [[ -n "${upgrade_pid}" || -n "${suite_pid}" ]]; do
  active_pids="$(jobs -pr; jobs -ps)"
  for pid in "${upgrade_pid}" "${suite_pid}"; do
    if [[ -z "${pid}" || $'\n'"${active_pids}"$'\n' == *$'\n'"${pid}"$'\n'* ]]; then
      continue
    fi
    worker_status=0
    wait "${pid}" || worker_status=$?
    if [[ "${pid}" == "${upgrade_pid}" ]]; then
      upgrade_pid=''
    else
      suite_pid=''
    fi
    if [[ "${worker_status}" -ne 0 ]]; then
      exit "${worker_status}"
    fi
  done
  if [[ -n "${upgrade_pid}" || -n "${suite_pid}" ]]; then
    sleep 1
  fi
done
echo 'PostgreSQL Docker 测试全部通过。'
