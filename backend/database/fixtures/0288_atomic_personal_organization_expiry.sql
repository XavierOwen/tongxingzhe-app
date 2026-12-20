-- Disposable synthetic PostgreSQL 16. The optional populated 0226 seed commits.
\set ON_ERROR_STOP on
\set atomic_account_0288 true
\if :{?seed_0226_atomic_account}
\set seed_0226_cross_family true
\endif
\if :{?check_0226_atomic_account}
\set check_0226_cross_family true
\endif
\ir 0281_cross_family_organization_history.sql
\unset atomic_account_0288
