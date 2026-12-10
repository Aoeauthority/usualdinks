-- =============================================================================
-- The Usual Dinks · Migration 0005 · In-app notifications (+ email outbox state)
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Rollback: rollback/20261210000500_down.sql
-- =============================================================================
begin;

create table public.notifications (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users(id) on delete cascade,
  type         text not null check (type in (
                 'waitlist_promoted', 'session_cancelled', 'session_reminder',
                 'score_confirmation_requested', 'score_confirmed', 'score_disputed',
                 'score_corrected', 'court_assignments_published', 'results_posted',
                 'admin_invitation', 'general')),
  title        text not null check (char_length(title) <= 120),
  body         text check (char_length(body) <= 1000),
  link_path    text check (link_path is null or link_path ~ '^/[A-Za-z0-9/_?=&.-]*$'),  -- internal paths only
  data         jsonb not null default '{}'::jsonb,
  read_at      timestamptz,
  email_status text not null default 'not_requested'
               check (email_status in ('not_requested', 'queued', 'sent', 'failed', 'suppressed')),
  created_at   timestamptz not null default now()
);
create index notifications_user_unread_idx on public.notifications (user_id, created_at desc) where read_at is null;
create index notifications_user_idx on public.notifications (user_id, created_at desc);
create index notifications_email_queue_idx on public.notifications (created_at) where email_status = 'queued';

alter table public.notifications enable row level security;
grant select on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;
create policy notifications_owner_read on public.notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy notifications_owner_mark_read on public.notifications for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Internal helper used by RPCs. Respects player email preferences when deciding
-- whether to queue an email (the Edge Function that sends mail reads the queue
-- with the service role).
create or replace function private.notify(
  p_user_id uuid, p_type text, p_title text, p_body text, p_link text, p_data jsonb, p_email_pref text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_email boolean := false;
begin
  if p_user_id is null then return; end if;
  if p_email_pref is not null then
    select case p_email_pref
             when 'session'  then pp.email_session_reminders
             when 'courts'   then pp.email_court_assignments
             when 'results'  then pp.email_results_posted
             when 'score'    then pp.email_score_requests
             when 'waitlist' then pp.email_waitlist_updates
             else false end
      into v_email
      from public.players p join public.player_preferences pp on pp.player_id = p.id
     where p.user_id = p_user_id;
    v_email := coalesce(v_email, true);  -- default on if preferences row not created yet
  end if;
  insert into public.notifications (user_id, type, title, body, link_path, data, email_status)
  values (p_user_id, p_type, p_title, p_body, p_link, coalesce(p_data, '{}'::jsonb),
          case when v_email then 'queued' else 'not_requested' end);
end $$;
revoke all on function private.notify(uuid, text, text, text, text, jsonb, text) from public, anon, authenticated;

commit;
