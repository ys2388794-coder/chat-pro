-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: joining a community respects max_members.
--
-- WHAT THIS CHANGES
-- * public.join_community(uuid) locks the community row, does nothing when the
--   caller is already a member, refuses with 'community_full' at the limit,
--   then adds the membership and recounts member_count. A null or zero
--   max_members means unlimited. An unknown community raises
--   'community_not_found'.
-- * The community_members insert policy used to let any signed-in user insert
--   themselves as a 'member', which skipped the function and the limit
--   entirely. Inserting a membership row directly is now owner-only; the
--   create-community flow (the owner inserting their own owner row) still
--   works, and everyone else joins through the function.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: create or replace, drop policy if exists.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create or replace function public.join_community(p_community_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare c public.communities; n integer;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into c from public.communities where id = p_community_id for update;
  if not found then raise exception 'community_not_found'; end if;
  if exists (
    select 1 from public.community_members
     where community_id = p_community_id and user_id = public.me()
  ) then
    return;
  end if;
  select count(*) into n from public.community_members where community_id = p_community_id;
  if c.max_members is not null and c.max_members > 0 and n >= c.max_members then
    raise exception 'community_full';
  end if;
  insert into public.community_members(community_id, user_id, role)
  values (p_community_id, public.me(), 'member');
  update public.communities c2
     set member_count = (select count(*) from public.community_members m where m.community_id = c2.id)
   where c2.id = p_community_id;
end $$;

revoke all on function public.join_community(uuid) from public;
revoke execute on function public.join_community(uuid) from anon;
grant execute on function public.join_community(uuid) to authenticated;

drop policy if exists com_members_insert on public.community_members;
create policy com_members_insert on public.community_members for insert to authenticated
  with check (public.is_community_owner(community_id));

commit;
