-- Workflow states for the development dataset (BD-TUD-003). FICTIONAL DATA ONLY.
-- Everything here lives in the second league (Lakeside Test Club) so the Usual Dinks demo league
-- stays identical to the 001A mock data and the statistics parity report keeps comparing like for like.
-- Covers: upcoming session with capacity, registrations, a waitlist, a late cancellation,
-- attendance outcomes, a score awaiting confirmation, a disputed score, and an open member invitation.

-- Two more fictional Lakeside players so the upcoming session can overflow into a waitlist.
insert into public.players (id, user_id, display_name, slug) values
  ('00000000-0000-4000-a000-000000000105', null, 'Lakeside Five', 'lakeside-five'),
  ('00000000-0000-4000-a000-000000000106', null, 'Lakeside Six', 'lakeside-six');
insert into public.league_members (league_id, player_id) values
  ('00000000-0000-4000-c000-000000000002', '00000000-0000-4000-a000-000000000105'),
  ('00000000-0000-4000-c000-000000000002', '00000000-0000-4000-a000-000000000106');

-- Completed session with every attendance outcome.
insert into public.play_sessions (id, league_id, season_id, title, starts_at, ends_at, capacity, status) values
  ('00000000-0000-4000-b000-000000000102', '00000000-0000-4000-c000-000000000002', '00000000-0000-4000-d000-000000000002',
   'Lakeside Sunday', '2026-11-22 09:00 America/New_York', '2026-11-22 11:00 America/New_York', 8, 'completed');
insert into public.session_registrations (session_id, player_id, status, attendance, late_cancel, cancelled_at) values
  ('00000000-0000-4000-b000-000000000102', '00000000-0000-4000-a000-000000000101', 'registered', 'present', false, null),
  ('00000000-0000-4000-b000-000000000102', '00000000-0000-4000-a000-000000000102', 'registered', 'late',    false, null),
  ('00000000-0000-4000-b000-000000000102', '00000000-0000-4000-a000-000000000103', 'registered', 'no_show', false, null),
  ('00000000-0000-4000-b000-000000000102', '00000000-0000-4000-a000-000000000104', 'registered', 'excused', false, null),
  ('00000000-0000-4000-b000-000000000102', '00000000-0000-4000-a000-000000000105', 'cancelled',  'unknown', true, '2026-11-22 07:30 America/New_York');

-- Upcoming session: capacity 4, four registered, two on the waitlist in order.
insert into public.play_sessions (id, league_id, season_id, title, starts_at, ends_at, capacity, status) values
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-c000-000000000002', '00000000-0000-4000-d000-000000000002',
   'Lakeside Sunday (upcoming)', '2027-01-10 09:00 America/New_York', '2027-01-10 11:00 America/New_York', 4, 'scheduled');
insert into public.session_registrations (session_id, player_id, status, waitlist_position) values
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-a000-000000000101', 'registered', null),
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-a000-000000000102', 'registered', null),
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-a000-000000000103', 'registered', null),
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-a000-000000000104', 'registered', null),
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-a000-000000000105', 'waitlisted', 1),
  ('00000000-0000-4000-b000-000000000103', '00000000-0000-4000-a000-000000000106', 'waitlisted', 2);

-- Two doubles matches on the completed session, still open. Neither counts toward standings
-- until it is final.
insert into public.matches (id, league_id, season_id, session_id, format, status, scoring_rules) values
  ('00000000-0000-4000-f000-000000000102', '00000000-0000-4000-c000-000000000002', '00000000-0000-4000-d000-000000000002',
   '00000000-0000-4000-b000-000000000102', 'doubles', 'scheduled', '{"games_to_win":1,"points_to_win":11,"win_by":2,"max_points":null}'),
  ('00000000-0000-4000-f000-000000000103', '00000000-0000-4000-c000-000000000002', '00000000-0000-4000-d000-000000000002',
   '00000000-0000-4000-b000-000000000102', 'doubles', 'scheduled', '{"games_to_win":1,"points_to_win":11,"win_by":2,"max_points":null}');
insert into public.match_participants (match_id, player_id, side) values
  ('00000000-0000-4000-f000-000000000102', '00000000-0000-4000-a000-000000000101', 1), ('00000000-0000-4000-f000-000000000102', '00000000-0000-4000-a000-000000000102', 1),
  ('00000000-0000-4000-f000-000000000102', '00000000-0000-4000-a000-000000000104', 2), ('00000000-0000-4000-f000-000000000102', '00000000-0000-4000-a000-000000000106', 2),
  ('00000000-0000-4000-f000-000000000103', '00000000-0000-4000-a000-000000000101', 1), ('00000000-0000-4000-f000-000000000103', '00000000-0000-4000-a000-000000000104', 1),
  ('00000000-0000-4000-f000-000000000103', '00000000-0000-4000-a000-000000000102', 2), ('00000000-0000-4000-f000-000000000103', '00000000-0000-4000-a000-000000000106', 2);

-- Drive the scoring states through the real RPCs, as the claimed player "Lakeside One"
-- (other.player@example.test), so the stored states are exactly what the app would produce.
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-9000-000000000006', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-9000-000000000006","role":"authenticated"}', true);
-- Match 102: submitted, awaiting the opponents' confirmation.
do $$ begin perform public.submit_match_score('00000000-0000-4000-f000-000000000102', '[{"s1":11,"s2":8}]', '00000000-0000-4000-8888-000000000102'); end $$;
-- Match 103: submitted; disputed below by an opponent.
do $$ begin perform public.submit_match_score('00000000-0000-4000-f000-000000000103', '[{"s1":11,"s2":9}]', '00000000-0000-4000-8888-000000000103'); end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '', true);

-- The disputing opponent (Lakeside Two) has no account in the dataset, so the dispute is recorded
-- as the RPC would record it: confirmation row + submission and match moved to "disputed".
insert into public.score_confirmations (submission_id, player_id, decision, reason)
select s.id, '00000000-0000-4000-a000-000000000102', 'dispute', 'Fictional dispute: we remember 9-11.'
from public.score_submissions s where s.match_id = '00000000-0000-4000-f000-000000000103' and s.status = 'pending';
update public.score_submissions set status = 'disputed', resolved_at = now()
 where match_id = '00000000-0000-4000-f000-000000000103' and status = 'pending';
update public.matches set status = 'disputed' where id = '00000000-0000-4000-f000-000000000103';

-- An open member invitation created by the Lakeside organizer through the RPC. The token is
-- discarded; the invitation exists only to exercise the organizer screens. No email is sent.
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-4000-9000-000000000005', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-9000-000000000005","role":"authenticated"}', true);
do $$ begin perform public.create_member_invitation('00000000-0000-4000-c000-000000000002', 'invitee@example.test'); end $$;
reset role;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '', true);
