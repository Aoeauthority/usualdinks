-- Entry point for the development seed. Run ONLY via scripts/seed-dev.sh.
-- psql variables required: seed_target (local|development); expected_project_ref for development.
\set ON_ERROR_STOP 1
begin;
select set_config('tud.seed_target', :'seed_target', true);
select set_config('tud.expected_project_ref', :'expected_project_ref', true);
\ir 00_guard.sql
\ir seed_dev_demo_league.sql
\ir 10_test_accounts_and_second_league.sql
\ir 20_workflow_states.sql
commit;
\echo SEED APPLIED
