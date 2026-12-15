## Agent skills

### Current work

Read [the delivery roadmap](docs/ROADMAP.md) and the assigned issue first. Use the linked requirement IDs and ADRs for the task. The roadmap describes future stages too. A parent issue or a green build alone does not authorize runtime access, deployment or closing a release gate.

For a bounded handoff, specify one result, the files in scope, behavior to preserve, evidence to return and when to stop. Delegate reference inventories, agreed synthetic fixtures and documentation to a low-cost worker when available. Keep decisions on deletion, authorship, permissions and transaction boundaries with the lead. Report unresolved cases without guessing.

### Issue tracker

Issues and PRDs are tracked in GitHub Issues via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Use the five canonical triage labels defined for this repository. See `docs/agents/triage-labels.md`.

### Domain docs

This repository uses a single-context domain-doc layout. See `docs/agents/domain.md`.

### CI infrastructure incidents

If GitHub Actions fails before repository commands run, do not change product code or repeatedly rerun the workflow. After two consecutive attempts show the same infrastructure error, follow the recovery policy in `docs/manual/09-local-docker-and-ci-testing.md`.

### Local PostgreSQL tests

Use `./tool/run_postgres_tests_in_docker.sh`. If a separate PostgreSQL test container is needed, remove that exact container and its anonymous volume with `docker rm --force --volumes <name>` when finished, unless it is intentionally kept for debugging.
