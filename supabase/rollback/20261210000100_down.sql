-- Rollback for 0100. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop table if exists private.rate_limits;
drop function if exists private.enforce_rate_limit(text, integer, interval);
drop trigger if exists audit_log_no_update on public.audit_log;
drop function if exists private.audit_log_immutable();
drop function if exists private.write_audit(text, text, uuid, uuid, text, jsonb, jsonb);
drop table if exists public.audit_log;
drop function if exists private.is_platform_admin();
drop table if exists public.platform_admins;
drop function if exists private.touch_updated_at();
drop type if exists public.confirmation_decision, public.submission_status, public.match_status, public.attendance_status,
  public.registration_status, public.session_status, public.season_status, public.match_format, public.league_role, public.record_status;
drop schema if exists private;
-- Default-privilege hardening is intentionally NOT reverted: re-opening anon
-- defaults is never a safe rollback. Extensions are left installed.
commit
