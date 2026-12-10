-- Rollback for 0600. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop function if exists public.get_my_profile();
drop function if exists public.admin_void_match(uuid, text);
drop function if exists public.admin_record_match_score(uuid, jsonb, text, uuid);
drop function if exists public.respond_to_score_submission(uuid, public.confirmation_decision, text);
drop function if exists public.submit_match_score(uuid, jsonb, uuid);
drop function if exists public.admin_create_match(uuid, public.match_format, uuid[], uuid[], uuid, uuid, uuid, uuid, smallint, timestamptz);
drop function if exists public.admin_cancel_session(uuid, text);
drop function if exists public.admin_set_attendance(uuid, public.attendance_status);
drop function if exists public.admin_remove_registration(uuid, text);
drop function if exists public.cancel_session_registration(uuid);
drop function if exists private.promote_from_waitlist(uuid);
drop function if exists public.register_for_session(uuid);
drop function if exists public.accept_admin_invitation(text);
drop function if exists public.create_admin_invitation(uuid, text, public.league_role);
drop function if exists public.admin_create_player(uuid, text, text);
drop function if exists public.admin_set_league_member(uuid, uuid, public.record_status, text);
drop function if exists public.join_league(uuid);
drop function if exists public.admin_create_league(text, text, text, text);
drop function if exists private.apply_final_score(uuid, jsonb, smallint);
drop function if exists private.validate_games(jsonb, jsonb);
drop function if exists private.require_uid();
commit
