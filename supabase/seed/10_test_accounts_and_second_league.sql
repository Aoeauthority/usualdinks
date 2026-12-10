-- Isolated test accounts + a second fictional league (for cross-league checks in the dev API).
-- All accounts are @example.test and have random, never-recorded passwords: sign in locally with a
-- magic link caught by Mailpit (http://127.0.0.1:54324). No real person's data appears here.
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                        confirmation_token, recovery_token, email_change_token_new, email_change, email_change_token_current, reauthentication_token, phone_change, phone_change_token)
select id::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', email,
       extensions.crypt(gen_random_uuid()::text, extensions.gen_salt('bf')), now(),
       '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '', '', '', '', ''
from (values
  ('00000000-0000-4000-9000-000000000001', 'platform.admin@example.test'),
  ('00000000-0000-4000-9000-000000000002', 'organizer@example.test'),
  ('00000000-0000-4000-9000-000000000003', 'scorekeeper@example.test'),
  ('00000000-0000-4000-9000-000000000004', 'player.alpha@example.test'),
  ('00000000-0000-4000-9000-000000000005', 'other.organizer@example.test'),
  ('00000000-0000-4000-9000-000000000006', 'other.player@example.test')) a(id, email);
insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
select u.id::text, u.id, jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true), 'email', null, now(), now()
from auth.users u where u.id::text like '00000000-0000-4000-9000-%';

insert into public.platform_admins (user_id) values ('00000000-0000-4000-9000-000000000001');
insert into public.league_admins (league_id, user_id, role) values
  ('00000000-0000-4000-c000-000000000001', '00000000-0000-4000-9000-000000000002', 'owner'),
  ('00000000-0000-4000-c000-000000000001', '00000000-0000-4000-9000-000000000003', 'scorekeeper');
-- The player.alpha account has claimed the "Player Alpha" demo profile.
update public.players set user_id = '00000000-0000-4000-9000-000000000004' where id = '00000000-0000-4000-a000-000000000001';

-- Second fictional league: Lakeside Test Club
insert into public.leagues (id, slug, name, timezone, description, visibility) values
  ('00000000-0000-4000-c000-000000000002', 'lakeside-test-club', 'Lakeside Test Club', 'America/New_York', 'FICTIONAL SECOND LEAGUE FOR ISOLATION TESTS', 'members');
insert into public.league_admins (league_id, user_id, role) values
  ('00000000-0000-4000-c000-000000000002', '00000000-0000-4000-9000-000000000005', 'owner');
insert into public.seasons (id, league_id, name, slug, starts_on, ends_on, status) values
  ('00000000-0000-4000-d000-000000000002', '00000000-0000-4000-c000-000000000002', '2026', '2026', '2026-01-01', '2026-12-31', 'active');
insert into public.players (id, user_id, display_name, slug) values
  ('00000000-0000-4000-a000-000000000101', '00000000-0000-4000-9000-000000000006', 'Lakeside One', 'lakeside-one'),
  ('00000000-0000-4000-a000-000000000102', null, 'Lakeside Two', 'lakeside-two'),
  ('00000000-0000-4000-a000-000000000103', null, 'Lakeside Three', 'lakeside-three'),
  ('00000000-0000-4000-a000-000000000104', null, 'Lakeside Four', 'lakeside-four');
insert into public.league_members (league_id, player_id) select '00000000-0000-4000-c000-000000000002', id
from public.players where slug like 'lakeside-%';
insert into public.player_private (player_id, phone) values ('00000000-0000-4000-a000-000000000101', '+1 555 010 0101');
insert into public.play_sessions (id, league_id, season_id, title, starts_at, ends_at, status) values
  ('00000000-0000-4000-b000-000000000101', '00000000-0000-4000-c000-000000000002', '00000000-0000-4000-d000-000000000002',
   'Lakeside Sunday', '2026-11-15 09:00 America/New_York', '2026-11-15 11:00 America/New_York', 'completed');
insert into public.matches (id, league_id, season_id, session_id, format, status, scoring_rules, winner_side, finalized_at) values
  ('00000000-0000-4000-f000-000000000101', '00000000-0000-4000-c000-000000000002', '00000000-0000-4000-d000-000000000002',
   '00000000-0000-4000-b000-000000000101', 'doubles', 'final', '{"games_to_win":1,"points_to_win":11,"win_by":2,"max_points":null}', 1, '2026-11-15 11:00 America/New_York');
insert into public.match_participants (match_id, player_id, side) values
  ('00000000-0000-4000-f000-000000000101', '00000000-0000-4000-a000-000000000101', 1), ('00000000-0000-4000-f000-000000000101', '00000000-0000-4000-a000-000000000102', 1),
  ('00000000-0000-4000-f000-000000000101', '00000000-0000-4000-a000-000000000103', 2), ('00000000-0000-4000-f000-000000000101', '00000000-0000-4000-a000-000000000104', 2);
insert into public.match_games (match_id, game_number, side1_points, side2_points) values ('00000000-0000-4000-f000-000000000101', 1, 11, 6);
