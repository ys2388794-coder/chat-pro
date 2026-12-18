-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: the three tables that were missing their foreign keys.
--
-- blocks, relay_messages and typing_indicators had no referential integrity at
-- all, so a row could point at a user or a conversation that does not exist.
-- Each constraint is added only when it is not already there, and only if the
-- existing rows pass (they do: all three tables are empty today).
--
-- WHAT IT DESTROYS: nothing. Adding a constraint never deletes rows; it would
-- fail instead, which is why each is guarded by an existence check.
-- SAFE TO RUN TWICE: guarded by pg_constraint lookups.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'blocks_owner_id_fkey' and conrelid = 'public.blocks'::regclass) then
    alter table public.blocks add constraint blocks_owner_id_fkey
      foreign key (owner_id) references public.profiles(id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'blocks_target_id_fkey' and conrelid = 'public.blocks'::regclass) then
    alter table public.blocks add constraint blocks_target_id_fkey
      foreign key (target_id) references public.profiles(id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'relay_messages_from_id_fkey' and conrelid = 'public.relay_messages'::regclass) then
    alter table public.relay_messages add constraint relay_messages_from_id_fkey
      foreign key (from_id) references public.profiles(id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'relay_messages_to_id_fkey' and conrelid = 'public.relay_messages'::regclass) then
    alter table public.relay_messages add constraint relay_messages_to_id_fkey
      foreign key (to_id) references public.profiles(id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'typing_indicators_conversation_id_fkey' and conrelid = 'public.typing_indicators'::regclass) then
    alter table public.typing_indicators add constraint typing_indicators_conversation_id_fkey
      foreign key (conversation_id) references public.conversations(id) on delete cascade;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'typing_indicators_user_id_fkey' and conrelid = 'public.typing_indicators'::regclass) then
    alter table public.typing_indicators add constraint typing_indicators_user_id_fkey
      foreign key (user_id) references public.profiles(id) on delete cascade;
  end if;
end $$;

commit;
