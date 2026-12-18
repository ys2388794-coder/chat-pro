-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: instants are friends-only, and one like per person per instant.
--
-- WHAT THIS ADDS
-- * public.instant_likes: one row per person per instant (post_id + user_id).
--   RLS: you read your own likes and the likes on your own instant, you insert
--   only as yourself, you delete only your own. No update.
-- * public.like_instant(uuid) now records the like once, ignores repeats, and
--   recomputes instants_posts.like_count from the rows, so the number is true
--   instead of a blind increment. It also refuses an instant the caller cannot
--   see.
-- * The read policy on public.instants_posts was "any signed-in user reads
--   every instant"; it is now the author and their mutual friends.
--
-- WHAT IT DESTROYS: nothing. Existing like_count values stay as they are until
-- the next like on that post recomputes them.
-- SAFE TO RUN TWICE: create-if-not-exists, drop policy if exists, create or
-- replace.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create table if not exists public.instant_likes (
  post_id uuid not null references public.instants_posts(id) on delete cascade,
  user_id text not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

alter table public.instant_likes enable row level security;

revoke all on public.instant_likes from public;
revoke all on public.instant_likes from anon;
revoke all on public.instant_likes from authenticated;
grant select, insert, delete on public.instant_likes to authenticated;

drop policy if exists instant_likes_select on public.instant_likes;
drop policy if exists instant_likes_insert on public.instant_likes;
drop policy if exists instant_likes_delete on public.instant_likes;

create policy instant_likes_select on public.instant_likes for select to authenticated
  using (
    user_id = public.me()
    or exists (select 1 from public.instants_posts p where p.id = post_id and p.author_id = public.me())
  );
create policy instant_likes_insert on public.instant_likes for insert to authenticated
  with check (user_id = public.me());
create policy instant_likes_delete on public.instant_likes for delete to authenticated
  using (user_id = public.me());

drop policy if exists instants_select on public.instants_posts;
create policy instants_select on public.instants_posts for select to authenticated
  using (author_id = public.me() or public.mutual_friends(author_id));

create or replace function public.like_instant(p_post_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare inserted boolean := false;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if not exists (
    select 1 from public.instants_posts p
     where p.id = p_post_id
       and (p.author_id = public.me() or public.mutual_friends(p.author_id))
  ) then return; end if;
  insert into public.instant_likes(post_id, user_id) values (p_post_id, public.me())
    on conflict (post_id, user_id) do nothing;
  inserted := found;
  if inserted then
    update public.instants_posts p
       set like_count = (select count(*) from public.instant_likes l where l.post_id = p.id)
     where p.id = p_post_id;
  end if;
end $$;

revoke all on function public.like_instant(uuid) from public;
revoke execute on function public.like_instant(uuid) from anon;
grant execute on function public.like_instant(uuid) to authenticated;

commit;
