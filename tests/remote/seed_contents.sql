-- Confirms the guarded development seed is present with every workflow state (BD-TUD-003). Read-only.
with c(label, got, want) as (values
  ('leagues (Usual Dinks demo + Lakeside)', (select count(*) from public.leagues where id in ('00000000-0000-4000-c000-000000000001','00000000-0000-4000-c000-000000000002')), 2),
  ('organizer/scorekeeper/owner staff rows', (select count(*) from public.league_admins where user_id::text like '00000000-0000-4000-9000-%'), 3),
  ('platform admin', (select count(*) from public.platform_admins where user_id = '00000000-0000-4000-9000-000000000001'), 1),
  ('seed accounts (all @example.test)', (select count(*) from auth.users where id::text like '00000000-0000-4000-9000-%' and email like '%@example.test'), 6),
  ('sessions', (select count(*) from public.play_sessions where league_id in ('00000000-0000-4000-c000-000000000001','00000000-0000-4000-c000-000000000002')), 7),
  ('waitlisted registrations', (select count(*) from public.session_registrations where status = 'waitlisted' and session_id = '00000000-0000-4000-b000-000000000103'), 2),
  ('attendance outcomes present/late/no_show/excused', (select count(distinct attendance) from public.session_registrations where session_id = '00000000-0000-4000-b000-000000000102' and attendance <> 'unknown'), 4),
  ('final doubles matches', (select count(*) from public.matches where status = 'final' and format = 'doubles' and league_id in ('00000000-0000-4000-c000-000000000001','00000000-0000-4000-c000-000000000002')), 19),
  ('score awaiting confirmation', (select count(*) from public.matches where id = '00000000-0000-4000-f000-000000000102' and status = 'awaiting_confirmation'), 1),
  ('disputed score', (select count(*) from public.matches where id = '00000000-0000-4000-f000-000000000103' and status = 'disputed'), 1),
  ('open member invitation', (select count(*) from public.admin_invitations where league_id = '00000000-0000-4000-c000-000000000002' and invite_type = 'member' and accepted_at is null), 1),
  ('standings rows for the demo season', (select count(*) from public.v_season_standings where season_id = '00000000-0000-4000-d000-000000000001'), 8))
select (case when got = want then 'PASS ' else 'FAIL ' end) || 'S ' || label || ' — expected ' || want || ', got ' || got from c;
