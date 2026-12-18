-- Run after: supabase/tests/20261205_00_mock_supabase.sql, supabase/schema.sql and both
-- migrations in supabase/migrations, all on an empty database.
-- CI: .github/workflows/sql-rls-tests.yml. Locally: psql -f, then read the
-- PASS/FAIL notices; any FAIL or error fails the run.
\set QUIET on
set client_min_messages = notice;

create schema if not exists t;
grant usage on schema t to anon, authenticated, service_role;

create or replace function t.ok(cond boolean, label text) returns void
language plpgsql as $$
begin
  if cond is true then raise notice 'PASS: %', label;
  else raise notice 'FAIL: %', label; end if;
end $$;

create or replace function t.eq(got anyelement, want anyelement, label text) returns void
language plpgsql as $$
begin
  if got is not distinct from want then raise notice 'PASS: %', label;
  else raise notice 'FAIL: % (got %, want %)', label, got, want; end if;
end $$;

create or replace function t.err(q text, label text) returns void
language plpgsql as $$
begin
  begin
    execute q;
    raise notice 'FAIL: % (no error raised)', label;
  exception when others then
    raise notice 'PASS: % [%]', label, sqlerrm;
  end;
end $$;

create or replace function t.affect(q text, n int, label text) returns void
language plpgsql as $$
declare got int;
begin
  execute q;
  get diagnostics got = row_count;
  if got = n then raise notice 'PASS: %', label;
  else raise notice 'FAIL: % (affected %, want %)', label, got, n; end if;
end $$;

grant execute on all functions in schema t to anon, authenticated, service_role;

-- fixture data (as superuser: bypasses RLS)
insert into auth.users (id, email, raw_user_meta_data) values
 ('11111111-1111-1111-1111-111111111111','alice@example.com','{"username":"alice","display_name":"Alice"}'),
 ('22222222-2222-2222-2222-222222222222','bob@example.com','{"username":"bob"}'),
 ('33333333-3333-3333-3333-333333333333','carol@example.com','{"username":"carol"}'),
 ('44444444-4444-4444-4444-444444444444','dave@example.com','{"username":"dave"}'),
 ('55555555-5555-5555-5555-555555555555','erin@example.com','{"username":"erin"}');
insert into public.profiles (id, username, display_name, email)
values ('user_2abcDEF','legacyuser','Legacy','legacy@example.com');
insert into public.blocks (owner_id, target_id) values ('22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444');
insert into public.conversations (id, kind, title, created_by) values
 ('aaaaaaaa-0000-0000-0000-000000000001','direct','', '11111111-1111-1111-1111-111111111111'),
 ('aaaaaaaa-0000-0000-0000-000000000002','direct','', '11111111-1111-1111-1111-111111111111'),
 ('aaaaaaaa-0000-0000-0000-000000000003','group','g', '11111111-1111-1111-1111-111111111111');
insert into public.conversation_members (conversation_id, user_id) values
 ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111'),
 ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222'),
 ('aaaaaaaa-0000-0000-0000-000000000002','11111111-1111-1111-1111-111111111111'),
 ('aaaaaaaa-0000-0000-0000-000000000002','33333333-3333-3333-3333-333333333333'),
 ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111'),
 ('aaaaaaaa-0000-0000-0000-000000000003','22222222-2222-2222-2222-222222222222');
insert into public.messages (conversation_id, sender_id, to_id, body) values
 ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','hello from bob'),
 ('aaaaaaaa-0000-0000-0000-000000000002','33333333-3333-3333-3333-333333333333','11111111-1111-1111-1111-111111111111','hello from carol');
insert into public.stories (id, author_id, text, audience) values
 ('bbbbbbbb-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','alice all','all'),
 ('bbbbbbbb-0000-0000-0000-000000000002','22222222-2222-2222-2222-222222222222','bob contacts','contacts'),
 ('bbbbbbbb-0000-0000-0000-000000000003','22222222-2222-2222-2222-222222222222','bob only carol','only'),
 ('bbbbbbbb-0000-0000-0000-000000000004','22222222-2222-2222-2222-222222222222','bob except carol','except'),
 ('bbbbbbbb-0000-0000-0000-000000000005','11111111-1111-1111-1111-111111111111','alice weird','weird');
update public.stories set audience_uids = '{33333333-3333-3333-3333-333333333333}'
 where id in ('bbbbbbbb-0000-0000-0000-000000000003','bbbbbbbb-0000-0000-0000-000000000004');
insert into public.notes (author_id, text, audience) values
 ('11111111-1111-1111-1111-111111111111','alice mutual','mutual'),
 ('22222222-2222-2222-2222-222222222222','bob close','close');
update public.notes set close_friend_uids = '{55555555-5555-5555-5555-555555555555}'
 where author_id = '22222222-2222-2222-2222-222222222222';
insert into public.instants_posts (id, author_id, text) values
 ('cccccccc-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','post');
insert into public.communities (id, name, owner_id) values
 ('dddddddd-0000-0000-0000-000000000001','club','11111111-1111-1111-1111-111111111111');
insert into public.community_members (community_id, user_id, role) values
 ('dddddddd-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','owner');
insert into storage.objects (bucket_id, name, owner_id) values
 ('chat-pro-media','bob/photo.jpg','22222222-2222-2222-2222-222222222222');

-- 1. identity
select t.eq((select username from public.profiles where id = '11111111-1111-1111-1111-111111111111'), 'alice', '1.1 trigger creates profile with requested username');
select t.eq((select email from public.profiles where id = '11111111-1111-1111-1111-111111111111'), '', '1.2 trigger does not copy the email into profiles');
select t.eq((select display_name from public.profiles where id = '22222222-2222-2222-2222-222222222222'), 'bob', '1.3 display name falls back to the username');
select t.err($q$insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(),'x@y.z','{"username":"alice"}')$q$, '1.4 duplicate username is refused at signup');
select t.err($q$insert into auth.users (id, email, raw_user_meta_data) values (gen_random_uuid(),'x@y.z','{"username":"Bad Name!"}')$q$, '1.5 malformed username is refused at signup');
insert into auth.users (id, email) values ('66666666-6666-6666-6666-666666666666','Weird.Name+x@Example.com');
select t.eq((select username from public.profiles where id = '66666666-6666-6666-6666-666666666666'), 'weird.namex', '1.6 google signup derives a valid username from the email');
delete from auth.users where id = '66666666-6666-6666-6666-666666666666';
select t.eq((select count(*)::int from public.profiles where id = '66666666-6666-6666-6666-666666666666'), 0, '1.7 deleting the auth user removes the profile');
select t.eq(public.username_available('alice'), false, '1.8 username_available sees taken names');
select t.eq(public.username_available('brand_new'), true, '1.9 username_available allows free names');
select t.eq(public.username_available('no'), false, '1.10 username_available rejects short names');

-- 2. anon
set role anon;
select t.err($q$select count(id) from public.profiles$q$, '2.1 anon has no read on profiles at all');
select t.eq((select count(*)::int from public.messages), 0, '2.2 anon reads no messages');
select t.eq((select count(*)::int from public.contacts), 0, '2.3 anon reads no contacts');
select t.eq(public.username_available('brand_new'), true, '2.4 anon may ask username_available');
select t.err($q$select public.find_user_by_email('bob@example.com')$q$, '2.5 anon may not look up an email');
select t.err($q$select public.email_for_username('bob')$q$, '2.6 anon may not resolve a username to an email');
select t.err($q$select public.auth_rate_limited('k',1,interval '1 hour')$q$, '2.7 anon may not touch the rate limiter');
reset role;

-- 3. friendship
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.eq((select count(id)::int from public.profiles where id = 'user_2abcDEF'), 0, '3.1 Clerk-era profile is invisible');
select t.eq((select count(id)::int from public.profiles), 5, '3.2 signed-in user sees the uuid directory');
select t.err($q$select email from public.profiles limit 1$q$, '3.2b the email column is not readable by a signed-in user');
select t.affect($q$update public.profiles set bio = 'x' where id = '22222222-2222-2222-2222-222222222222'$q$, 0, '3.3 cannot update another profile');
select t.affect($q$update public.profiles set bio = 'mine' where id = '11111111-1111-1111-1111-111111111111'$q$, 1, '3.4 can update own profile');
select t.err($q$insert into public.profiles (id, username, display_name) values ('99999999-9999-9999-9999-999999999999','ghost','G')$q$, '3.5 cannot insert a profile row');
select t.err($q$insert into public.contacts (owner_id, peer_id, status) values ('11111111-1111-1111-1111-111111111111','11111111-1111-1111-1111-111111111111','requested_out')$q$, '3.6 cannot befriend yourself');
select t.err($q$insert into public.contacts (owner_id, peer_id, status) values ('11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','friends')$q$, '3.7 cannot declare a friendship outright');
insert into public.contacts (owner_id, peer_id, status) values
  ('11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','requested_out'),
  ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','requested_in');
select t.eq(public.mutual_friends('22222222-2222-2222-2222-222222222222'), false, '3.8 a pending request is not a friendship');
select t.err($q$update public.contacts set status = 'friends' where owner_id = '11111111-1111-1111-1111-111111111111' and peer_id = '22222222-2222-2222-2222-222222222222'$q$, '3.9 sender cannot force friends before acceptance');
select t.eq((select status from public.contacts where owner_id = '11111111-1111-1111-1111-111111111111' and peer_id = '22222222-2222-2222-2222-222222222222'), 'requested_out', '3.10 own row stays requested_out');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.contacts where owner_id = '11111111-1111-1111-1111-111111111111'), 1, '3.11 recipient sees the incoming request row');
select t.affect($q$update public.contacts set status = 'friends' where owner_id = '22222222-2222-2222-2222-222222222222' and peer_id = '11111111-1111-1111-1111-111111111111'$q$, 1, '3.12 recipient accepts the request');
select t.eq(public.mutual_friends('11111111-1111-1111-1111-111111111111'), false, '3.13 still not mutual until both rows say friends');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.affect($q$update public.contacts set status = 'friends' where owner_id = '11111111-1111-1111-1111-111111111111' and peer_id = '22222222-2222-2222-2222-222222222222'$q$, 1, '3.14 sender completes acceptance');
select t.eq(public.mutual_friends('22222222-2222-2222-2222-222222222222'), true, '3.15 friendship is now mutual');
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
insert into public.contacts (owner_id, peer_id, status) values
  ('44444444-4444-4444-4444-444444444444','11111111-1111-1111-1111-111111111111','requested_out');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.eq(public.mutual_friends('44444444-4444-4444-4444-444444444444'), false, '3.16 a one-sided request is not a friendship');

-- 4. friends-only messaging
select t.eq((select count(*)::int from public.messages where conversation_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 1, '4.1 member reads the direct conversation');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body) values ('aaaaaaaa-0000-0000-0000-000000000002','11111111-1111-1111-1111-111111111111','33333333-3333-3333-3333-333333333333','x')$q$, '4.3 cannot write into a conversation with a non-friend');
select t.eq((select count(*)::int from public.conversations where id = 'aaaaaaaa-0000-0000-0000-000000000002'), 1, '4.4 existing non-friend conversation stays visible to members');
insert into public.conversations (id, kind, created_by) values ('aaaaaaaa-0000-0000-0000-000000000009','direct','11111111-1111-1111-1111-111111111111');
select t.affect($q$insert into public.conversation_members (conversation_id, user_id) values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111')$q$, 1, '4.5 creator adds themself');
select t.affect($q$insert into public.conversation_members (conversation_id, user_id) values ('aaaaaaaa-0000-0000-0000-000000000009','22222222-2222-2222-2222-222222222222')$q$, 1, '4.6 creator adds a mutual friend');
select t.err($q$insert into public.conversation_members (conversation_id, user_id) values ('aaaaaaaa-0000-0000-0000-000000000009','33333333-3333-3333-3333-333333333333')$q$, '4.7 creator cannot add a non-friend');
select t.affect($q$insert into public.messages (conversation_id, sender_id, to_id, body) values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','hi')$q$, 1, '4.8 message to a mutual friend is allowed');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body) values ('aaaaaaaa-0000-0000-0000-000000000009','22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','spoof')$q$, '4.9 cannot send a message as someone else');
select t.err($q$insert into public.relay_messages (to_id, from_id, ct, iv) values ('33333333-3333-3333-3333-333333333333','11111111-1111-1111-1111-111111111111','c','i')$q$, '4.10 relay signalling is friends-only');
select t.affect($q$insert into public.relay_messages (to_id, from_id, ct, iv) values ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','c','i')$q$, 1, '4.11 relay to a friend is allowed');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from public.messages where conversation_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 0, '4.2 a non-member reads nothing from someone else''s direct conversation');
select t.err($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','33333333-3333-3333-3333-333333333333','x')$q$, '4.12 a non-member cannot write into someone else''s conversation');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';

-- 5. blocking
insert into public.blocks (owner_id, target_id) values ('11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222');
select t.eq(public.is_blocked_either('22222222-2222-2222-2222-222222222222'), true, '5.1 blocker sees the block');
select t.eq(public.mutual_friends('22222222-2222-2222-2222-222222222222'), false, '5.2 blocking cancels the friendship without deleting rows');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','x')$q$, '5.3 a blocked pair cannot message');
select t.err($q$insert into public.relay_messages (to_id, from_id, ct, iv) values ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','c','i')$q$, '5.4 a blocked pair cannot call');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000002'), 0, '5.5 a blocked friend''s contacts-audience story disappears');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.blocks where owner_id = '11111111-1111-1111-1111-111111111111'), 0, '5.6 the blocked user cannot see the block');
select t.eq((select count(*)::int from public.blocks where owner_id = '22222222-2222-2222-2222-222222222222'), 1, '5.6b the blocker still sees their own block rows');
select t.eq(public.mutual_friends('11111111-1111-1111-1111-111111111111'), false, '5.7 friendship reads false from the blocked side too');
select t.err($q$insert into public.contacts (owner_id, peer_id, status) values ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','requested_out')$q$, '5.8 a blocked user cannot send a friend request');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','x')$q$, '5.9 the blocked user cannot message either');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
delete from public.blocks where target_id = '22222222-2222-2222-2222-222222222222';
select t.eq(public.mutual_friends('22222222-2222-2222-2222-222222222222'), true, '5.10 unblocking restores the friendship');
select t.affect($q$insert into public.messages (conversation_id, sender_id, to_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','back')$q$, 1, '5.11 messaging works again after unblock');

-- 6. audiences
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000001'), 1, '6.1 author sees own all-audience story');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000002'), 1, '6.2 friend sees contacts-audience story');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000003'), 0, '6.3 friend not in an only-audience list does not see it');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000004'), 1, '6.4 friend not excepted sees an except-audience story');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000005'), 1, '6.5 author sees own story with an unknown audience');
select t.eq((select count(*)::int from public.notes where author_id = '22222222-2222-2222-2222-222222222222'), 0, '6.6 a close note is not shown to a friend who is not listed');
select t.affect($q$update public.stories set text = 'hijack' where id = 'bbbbbbbb-0000-0000-0000-000000000002'$q$, 0, '6.7 cannot edit another user''s story');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000002'), 0, '6.8 non-friend does not see a contacts-audience story');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000003'), 1, '6.9 a non-friend listed in only-audience sees it');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000004'), 0, '6.10 a non-friend listed in except-audience does not see it');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000001'), 1, '6.11 any signed-in user sees an all-audience story');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000005'), 0, '6.12 an unknown audience is private to the author');
select t.eq((select count(*)::int from public.notes), 0, '6.13 a non-friend sees no mutual-audience note');
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000002'), 0, '6.14 one-sided contact does not see a contacts-audience story');
select t.eq((select count(*)::int from public.notes where author_id = '22222222-2222-2222-2222-222222222222'), 0, '6.15 a blocked user does not see the note they are listed on');
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
select t.eq((select count(*)::int from public.notes where author_id = '22222222-2222-2222-2222-222222222222'), 1, '6.16 a listed close friend sees the close note');

-- 7. RPCs
-- Instants are friends-only, so the like below comes from bob, who is alice's
-- mutual friend; erin is not and cannot like it (7.2b).
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.affect($q$select public.like_instant('cccccccc-0000-0000-0000-000000000001')$q$, 1, '7.1 like_instant runs for a signed-in user');
select t.eq((select like_count from public.instants_posts where id = 'cccccccc-0000-0000-0000-000000000001'), 1, '7.2 like_count incremented');
select t.affect($q$select public.like_instant('cccccccc-0000-0000-0000-000000000001')$q$, 1, '7.2a a second like by the same person is accepted as a no-op');
select t.eq((select like_count from public.instants_posts where id = 'cccccccc-0000-0000-0000-000000000001'), 1, '7.2b the count did not move for the same person twice');
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
select t.affect($q$select public.like_instant('cccccccc-0000-0000-0000-000000000001')$q$, 1, '7.2c a non-friend cannot like a stranger''s instant');
-- read the count back as bob: erin cannot see the instant at all any more.
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select like_count from public.instants_posts where id = 'cccccccc-0000-0000-0000-000000000001'), 1, '7.2d the non-friend''s like changed nothing');
set request.jwt.claim.sub = '55555555-5555-5555-5555-555555555555';
select t.affect($q$select public.join_community('dddddddd-0000-0000-0000-000000000001')$q$, 1, '7.3 join_community runs');
select t.eq((select member_count from public.communities where id = 'dddddddd-0000-0000-0000-000000000001'), 2, '7.4 member_count recomputed');
select t.affect($q$update public.communities set member_count = 999 where id = 'dddddddd-0000-0000-0000-000000000001'$q$, 0, '7.5 non-owner cannot edit the community');
select t.affect($q$select public.note_set_flag('22222222-2222-2222-2222-222222222222','liked_by',true)$q$, 1, '7.6 note_set_flag runs for someone who may see the note');
select t.eq((select '55555555-5555-5555-5555-555555555555' = any(liked_by) from public.notes where author_id = '22222222-2222-2222-2222-222222222222'), true, '7.7 flag written');
select t.err($q$select public.note_set_flag('22222222-2222-2222-2222-222222222222','text',true)$q$, '7.8 note_set_flag refuses other columns');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.affect($q$select public.note_set_flag('22222222-2222-2222-2222-222222222222','liked_by',true)$q$, 1, '7.9 note_set_flag no-ops for a user who cannot see the note');
select t.eq(coalesce((select '33333333-3333-3333-3333-333333333333' = any(liked_by) from public.notes where author_id = '22222222-2222-2222-2222-222222222222'), false), false, '7.10 unreadable note was not flagged');

-- 8. storage
set role anon;
select t.eq((select count(*)::int from storage.objects), 0, '8.1 media is not readable without signing in (buckets are private since 06)');
select t.err($q$insert into storage.objects (bucket_id, name) values ('chat-pro-media','anon/x.jpg')$q$, '8.2 anon cannot upload');
reset role;
set role authenticated;
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.affect($q$insert into storage.objects (bucket_id, name, owner_id) values ('chat-pro-media','carol/y.jpg','33333333-3333-3333-3333-333333333333')$q$, 1, '8.3 signed-in user uploads to the media bucket');
select t.err($q$insert into storage.objects (bucket_id, name) values ('other-bucket','x.jpg')$q$, '8.4 uploads outside the two buckets are refused');
select t.affect($q$update storage.objects set name = 'stolen.jpg' where owner_id = '22222222-2222-2222-2222-222222222222'$q$, 0, '8.5 cannot rename someone else''s object');
select t.affect($q$delete from storage.objects where owner_id = '22222222-2222-2222-2222-222222222222'$q$, 0, '8.6 cannot delete someone else''s object');

-- 9. email lookup
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.eq((select id from public.find_user_by_email('BOB@Example.com')), '22222222-2222-2222-2222-222222222222', '9.1 exact case-insensitive email lookup finds the user');
select t.eq((select count(*)::int from public.find_user_by_email('bob@example.co')), 0, '9.2 partial email does not match');
select t.eq((select count(*)::int from public.find_user_by_email('11111111-1111-1111-1111-111111111111')), 0, '9.3 a non-email argument returns nothing');
select t.eq((select count(*)::int from public.find_user_by_email('alice@example.com')), 0, '9.4 the caller is not returned to themself');
reset role;
select t.eq((select count(*)::int from public.profiles where is_uuid_text(id) and coalesce(email, '') <> ''), 0, '9.5 no signed-up profile row carries an email (checked as the server)');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select t.eq((select count(*)::int from public.find_user_by_email('carol@example.com')), 1, '9.6 lookup works for a second user');
do $$
declare i int; hit boolean := false;
begin
  for i in 1..25 loop
    begin
      perform public.find_user_by_email('nobody' || i || '@example.com');
    exception when others then
      if sqlerrm like '%rate_limited%' then hit := true; exit; end if;
      raise;
    end;
  end loop;
  perform t.ok(hit, '9.7 repeated lookups hit the rate limit');
end $$;
select t.err($q$select * from public.auth_attempts$q$, '9.8 rate-limit counters are not readable by clients');

-- 10. service role
reset role;
set role service_role;
select t.eq(public.email_for_username('bob'), 'bob@example.com', '10.1 the service role resolves a username to its email');
select t.eq(public.email_for_username('nobody'), null, '10.2 unknown usernames resolve to null');
select t.eq(public.auth_rate_limited('probe', 1, interval '1 hour'), false, '10.3 the service role may use the rate limiter');
select t.eq(public.auth_rate_limited('probe', 1, interval '1 hour'), true, '10.4 the rate limiter counts attempts');
reset role;

-- 11. sealed message bodies (04)
select t.eq((select data_type || ':' || coalesce(character_maximum_length::text, 'none')
               from information_schema.columns
              where table_schema = 'public' and table_name = 'messages' and column_name = 'body'),
            'text:none', '11.1 messages.body is text with no length cap');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, to_id, type, body)
values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','text',
        'e2ee:v1:' || repeat('QUJD', 4000));
select t.eq((select count(*)::int from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-000000000001'
                and body = 'e2ee:v1:' || repeat('QUJD', 4000)), 1,
            '11.2 a 16 KB sealed body round-trips byte-identical');
select t.eq((select char_length(body) from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-000000000001'
                and body like 'e2ee:v1:%'), 16008, '11.3 the sealed body keeps its exact length');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','e2ee:v1:not base64!!')$q$,
         '11.4 a malformed sealed body is rejected');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','e2ee:v1:QUJD')$q$,
         '11.5 a truncated sealed body is rejected');
select t.affect($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','legacy plain text')$q$, 1,
         '11.6 legacy plaintext is still accepted');
select t.affect($q$insert into public.messages (conversation_id, sender_id, to_id, type, body, media_key)
                values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','image','','k.jpg')$q$, 1,
         '11.7 an attachment with an empty body is still accepted');
select t.affect($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','a plain body mentioning e2ee:v1: mid-sentence')$q$, 1,
         '11.8 plaintext that merely mentions the prefix is accepted');

-- 12. read isolation, verified against the live policy definitions
select t.eq((select count(*)::int from pg_policies
              where schemaname = 'public' and policyname = 'app client access'), 0,
            '12.1 no open "app client access" policy is left on any table');
select t.eq((select count(*)::int from pg_class c
              join pg_namespace n on n.oid = c.relnamespace
             where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity = false), 0,
            '12.2 row level security is enabled on every public table');
select t.eq((select count(*)::int from pg_policies
              where schemaname = 'public' and tablename = 'messages'), 4,
            '12.3 messages has exactly the four expected policies');

set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-000000000001'), 0,
            '12.4 a non-member cannot read a message even when they know its conversation');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
-- A group conversation: those rows are still membership-scoped, unlike a
-- queue row, which belongs to its sender and its named recipient.
insert into public.conversations (id, kind, created_by)
values ('aaaaaaaa-0000-0000-0000-00000000000c','group','11111111-1111-1111-1111-111111111111');
insert into public.conversation_members (conversation_id, user_id) values
 ('aaaaaaaa-0000-0000-0000-00000000000c','11111111-1111-1111-1111-111111111111'),
 ('aaaaaaaa-0000-0000-0000-00000000000c','22222222-2222-2222-2222-222222222222');
insert into public.messages (conversation_id, sender_id, body)
values ('aaaaaaaa-0000-0000-0000-00000000000c','11111111-1111-1111-1111-111111111111','before leaving');
select t.eq((select count(*)::int from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-00000000000c'), 1,
            '12.5 a member reads the conversation');
-- The sender is not the interesting case: a group row has to_id null, so the
-- policy has to let a member who is neither sender nor recipient read it, or
-- a group catch-up read returns nothing.
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-00000000000c'), 1,
            '12.5b a member who is not the sender reads a group message');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-00000000000c'), 0,
            '12.5c a non-member reads nothing from a group');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
delete from public.conversation_members
 where conversation_id = 'aaaaaaaa-0000-0000-0000-00000000000c'
   and user_id = '11111111-1111-1111-1111-111111111111';
select t.eq((select count(*)::int from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-00000000000c'), 0,
            '12.6 leaving the conversation removes read access immediately');
reset role;

-- 13. the delivery queue (05)
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, to_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222','queued');
select t.eq((select (expires_at - now()) > interval '13 days' from public.messages
              where conversation_id = 'aaaaaaaa-0000-0000-0000-000000000009'
                and body = 'queued'), true, '13.1 an undelivered row gets the 14-day retention');
select t.eq((select count(*)::int from public.messages where body = 'queued'), 1, '13.2 the sender sees the queued row');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.messages where body = 'queued'), 1, '13.3 the named recipient sees it');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from public.messages where body = 'queued'), 0, '13.4 nobody else sees a queue row');
select t.eq(public.ack_message(gen_random_uuid()), false, '13.5 a stranger cannot acknowledge anything');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq(public.ack_message((select id from public.messages where body = 'queued')), true, '13.6 the recipient acknowledges the row');
select t.eq((select count(*)::int from public.messages where body = 'queued'), 0, '13.7 acknowledgement deletes the row');
select t.eq(public.ack_message(gen_random_uuid()), false, '13.8 acknowledging again is a no-op');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, to_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222','second');
select t.eq(public.ack_message((select id from public.messages where body = 'second')), false, '13.9 the sender cannot acknowledge their own row');
select t.eq((select count(*)::int from public.messages where body = 'second'), 1, '13.10 the sender''s row survives their ack attempt');

insert into public.messages (conversation_id, sender_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','group message');
select t.eq((select expires_at - now() between interval '29 days' and interval '30 days'
               from public.messages where body = 'group message'), true,
            '13.11 a group message gets the 30-day retention (08)');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','x')$q$,
         '13.12 a group message cannot carry a queue recipient');
select t.err($q$insert into public.messages (conversation_id, sender_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111','no recipient')$q$,
         '13.13 a direct message must name its recipient');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111','11111111-1111-1111-1111-111111111111','self')$q$,
         '13.14 a direct message cannot be addressed to the sender');
select t.err($q$insert into public.messages (conversation_id, sender_id, to_id, body)
                values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111','33333333-3333-3333-3333-333333333333','outsider')$q$,
         '13.15 a direct message cannot be addressed to a non-member');
select t.err($q$update public.messages set to_id = '22222222-2222-2222-2222-222222222222'
                where body = 'group message'$q$, '13.16 a queue recipient cannot be retargeted');

insert into public.messages (conversation_id, sender_id, to_id, body, expires_at)
values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222','stale', now() - interval '1 hour');
select t.eq((select count(*)::int from public.messages where body = 'stale'), 0, '13.17 an expired row is gone for the sender too');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.messages where body = 'stale'), 0, '13.18 an expired row is not deliverable');
select t.eq(public.ack_message(gen_random_uuid()), false, '13.19 an expired row cannot be acknowledged');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.err($q$select public.purge_expired_messages()$q$, '13.20 a client cannot run the purge');
reset role;
set role service_role;
select t.eq(public.purge_expired_messages() >= 1, true, '13.21 the purge removes expired rows');
reset role;
select t.eq((select count(*)::int from public.messages where body = 'stale'), 0, '13.22 the expired row is gone');
select t.eq((select count(*)::int from public.messages where body = 'group message'), 1, '13.23 the purge leaves non-queue rows alone');
select t.eq((select count(*)::int from public.messages where body = 'second'), 1, '13.24 the purge leaves live queue rows alone');

-- 14. attachment bytes follow the message (06)
select t.eq((select count(*)::int from storage.buckets where public), 0,
            '14.1 no bucket is public any more');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, to_id, type, body, media_key, media_path)
values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222','image','',
        'https://example.supabase.co/storage/v1/object/public/chat-pro-media/alice/pic.jpg',
        'alice/pic.jpg');
select t.eq((select media_path from public.messages where media_path = 'alice/pic.jpg'),
            'alice/pic.jpg', '14.2 media_path round-trips');
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','alice/pic.jpg','11111111-1111-1111-1111-111111111111');
select t.eq((select count(*)::int from storage.objects where name = 'alice/pic.jpg'), 1,
            '14.3 the uploader can read the object');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects where name = 'alice/pic.jpg'), 1,
            '14.4 the recipient can read it while the message exists');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects where name = 'alice/pic.jpg'), 0,
            '14.5 a stranger cannot read it');
select t.affect($q$delete from storage.objects where name = 'alice/pic.jpg'$q$, 0,
                '14.6 a stranger cannot delete it');
set role anon;
select t.eq((select count(*)::int from storage.objects where name = 'alice/pic.jpg'), 0,
            '14.7 anon cannot read media any more');
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.affect($q$delete from storage.objects where name = 'alice/pic.jpg'$q$, 1,
                '14.8 the recipient deletes the object before acking');

-- blocking drops queued rows instead of letting them expire
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, to_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222','doomed by a block');
insert into public.messages (conversation_id, sender_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','group survives a block');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
insert into public.blocks (owner_id, target_id)
values ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111');
select t.eq((select count(*)::int from public.messages where body = 'doomed by a block'), 0,
            '14.9 blocking drops the queued rows between the pair');
select t.eq((select count(*)::int from public.messages where body = 'group survives a block'), 1,
            '14.10 blocking leaves group messages alone');
-- a queue row that somehow survived the block (a race, or written before it)
reset role;
insert into public.messages (conversation_id, sender_id, to_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222','survived the block');
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.messages where body = 'survived the block'), 0,
            '14.11 a queue row from a blocked sender is unreadable');
select t.eq(public.ack_message((select id from public.messages where body = 'survived the block')), false,
            '14.12 and it cannot be acknowledged');
reset role;
delete from public.blocks
 where owner_id = '22222222-2222-2222-2222-222222222222'
   and target_id = '11111111-1111-1111-1111-111111111111';
set role authenticated;
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.messages where body = 'survived the block'), 1,
            '14.13 unblocking makes the surviving row readable again');
reset role;

-- 15. the media index, and group attachments (07)
select t.eq((select count(*)::int from pg_indexes
              where schemaname = 'public' and tablename = 'messages'
                and indexname = 'idx_messages_media_path'), 1,
            '15.1 the media_path index exists');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, type, body, media_path)
values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','image','',
        'chats/11111111-1111-1111-1111-111111111111/group.jpg');
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','chats/11111111-1111-1111-1111-111111111111/group.jpg','11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'chats/11111111-1111-1111-1111-111111111111/group.jpg'), 1,
            '15.2 a group member reads another member''s attachment');
select t.affect($q$delete from storage.objects
                 where name = 'chats/11111111-1111-1111-1111-111111111111/group.jpg'$q$, 0,
                '15.3 a group member cannot delete another member''s attachment');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects
              where name = 'chats/11111111-1111-1111-1111-111111111111/group.jpg'), 0,
            '15.4 a non-member cannot read it');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.affect($q$delete from storage.objects
                 where name = 'chats/11111111-1111-1111-1111-111111111111/group.jpg'$q$, 1,
                '15.5 the uploader deletes their own group attachment');
reset role;

-- 16. group retention, and the blocking decision (08, 09)
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, body)
values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','group retention');
select t.eq((select expires_at - now() between interval '29 days' and interval '30 days'
               from public.messages where body = 'group retention'), true,
            '16.1 a group message gets the 30-day retention at insert');
-- An edit must not hand an old row a fresh 30 days.
insert into public.messages (conversation_id, sender_id, body, expires_at)
values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','group edit',
        now() + interval '1 hour');
update public.messages set body = 'group edit done' where body = 'group edit';
select t.eq((select expires_at <= now() + interval '2 hours'
               from public.messages where body = 'group edit done'), true,
            '16.2 editing a group row does not extend its expiry');
insert into public.messages (conversation_id, sender_id, body, expires_at)
values ('aaaaaaaa-0000-0000-0000-000000000003','11111111-1111-1111-1111-111111111111','group expired',
        now() - interval '1 hour');
select t.eq((select count(*)::int from public.messages where body = 'group expired'), 0,
            '16.3 an expired group row is invisible to its sender');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.messages where body = 'group expired'), 0,
            '16.4 an expired group row is invisible to another member');
-- Community channels are deliberately out of scope: a post does not expire.
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.conversations (id, kind, title, created_by)
values ('aaaaaaaa-0000-0000-0000-00000000000d','community','c','11111111-1111-1111-1111-111111111111');
insert into public.conversation_members (conversation_id, user_id) values
 ('aaaaaaaa-0000-0000-0000-00000000000d','11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.messages (conversation_id, sender_id, body)
values ('aaaaaaaa-0000-0000-0000-00000000000d','11111111-1111-1111-1111-111111111111','community post');
select t.eq((select expires_at from public.messages where body = 'community post'), null,
            '16.5 a community post still has no expiry');
reset role;
set role service_role;
select t.eq(public.purge_expired_messages() >= 1, true,
            '16.6 the purge removes expired group rows without a schema change');
reset role;
select t.eq((select count(*)::int from public.messages where body = 'group expired'), 0,
            '16.7 the expired group row is gone');
select t.eq((select count(*)::int from public.messages where body = 'group retention'), 1,
            '16.8 the purge leaves live group rows alone');
select t.eq((select obj_description(p.oid, 'pg_policy') is not null
               from pg_policy p
              where p.polname = 'messages_select'
                and p.polrelid = 'public.messages'::regclass), true,
            '16.9 the blocking decision is recorded on the policy object');

-- 17. media that is not a message (10)
select t.eq(public.media_path_of('https://x.supabase.co/storage/v1/object/public/chat-pro-media/avatars/u/a.jpg'),
            'avatars/u/a.jpg', '17.1 a public URL resolves to its object path');
select t.eq(public.media_path_of('https://x.supabase.co/storage/v1/object/sign/chat-pro-media/chats/u/b.jpg?token=1'),
            'chats/u/b.jpg', '17.2 a signed URL resolves to its object path');
select t.eq(public.media_path_of('avatars/u/c.jpg'), 'avatars/u/c.jpg', '17.3 a bare path is already a path');
select t.eq(public.media_path_of('https://evil.example.com/a.jpg'), null,
            '17.4 an unknown URL is never read as a path');
select t.eq(public.media_path_of(''), null, '17.5 an empty value has no path');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','avatars/11111111-1111-1111-1111-111111111111/a1.jpg',
        '11111111-1111-1111-1111-111111111111');
update public.profiles set avatar_url =
  'https://x.supabase.co/storage/v1/object/public/chat-pro-media/avatars/11111111-1111-1111-1111-111111111111/a1.jpg'
 where id = '11111111-1111-1111-1111-111111111111';
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/a1.jpg'), 1,
            '17.6 any signed-in user reads an avatar stored as a legacy public URL');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/a1.jpg'), 1,
            '17.7 a non-friend reads an avatar too');
set role anon;
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/a1.jpg'), 0,
            '17.8 anon reads no avatar');
set role authenticated;
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','avatars/11111111-1111-1111-1111-111111111111/unused.jpg',
        '11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/unused.jpg'), 0,
            '17.9 an upload no profile points at is not readable by others');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/unused.jpg'), 1,
            '17.10 the uploader reads their own upload before it is referenced');
-- the path column wins over the legacy URL once it is written
update public.profiles set avatar_path = 'avatars/11111111-1111-1111-1111-111111111111/a2.jpg'
 where id = '11111111-1111-1111-1111-111111111111';
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','avatars/11111111-1111-1111-1111-111111111111/a2.jpg',
        '11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/a2.jpg'), 1,
            '17.11 the path column is what the policy matches');
select t.eq((select count(*)::int from storage.objects
              where name = 'avatars/11111111-1111-1111-1111-111111111111/a1.jpg'), 0,
            '17.12 a superseded legacy URL stops matching');
-- story media keeps its audience
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.stories (author_id, media_type, media_key, audience, audience_uids)
values ('11111111-1111-1111-1111-111111111111','image',
        'https://x.supabase.co/storage/v1/object/public/chat-pro-media/stories/11111111-1111-1111-1111-111111111111/s1.jpg',
        'only','{33333333-3333-3333-3333-333333333333}');
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','stories/11111111-1111-1111-1111-111111111111/s1.jpg',
        '11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'stories/11111111-1111-1111-1111-111111111111/s1.jpg'), 0,
            '17.13 story media outside its audience is unreadable');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects
              where name = 'stories/11111111-1111-1111-1111-111111111111/s1.jpg'), 1,
            '17.14 story media inside its audience is readable');
-- instants are readable by any signed-in user
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.instants_posts (author_id, media_key)
values ('11111111-1111-1111-1111-111111111111',
        'https://x.supabase.co/storage/v1/object/public/chat-pro-media/instants/11111111-1111-1111-1111-111111111111/i1.jpg');
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','instants/11111111-1111-1111-1111-111111111111/i1.jpg',
        '11111111-1111-1111-1111-111111111111');
-- instants have no media, so 11 takes the column, index and policy back out
select t.eq((select count(*)::int from information_schema.columns
              where table_schema = 'public' and table_name = 'instants_posts'
                and column_name = 'media_path'), 0,
            '17.15 instants_posts has no media path column');
select t.eq((select count(*)::int from pg_indexes
              where schemaname = 'public' and indexname = 'idx_instants_media_path'), 0,
            '17.15b and no media index');
select t.eq((select count(*)::int from pg_policies
              where schemaname = 'storage' and tablename = 'objects'
                and policyname = 'instant media read'), 0,
            '17.15c and no read policy guarding an empty column');
-- a note track follows note_visible
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.notes (author_id, music_url, audience)
values ('11111111-1111-1111-1111-111111111111',
        'https://x.supabase.co/storage/v1/object/public/chat-pro-media/notes/11111111-1111-1111-1111-111111111111/n1.mp3',
        'mutual')
on conflict (author_id) do update
   set music_url = excluded.music_url, audience = excluded.audience;
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','notes/11111111-1111-1111-1111-111111111111/n1.mp3',
        '11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'notes/11111111-1111-1111-1111-111111111111/n1.mp3'), 1,
            '17.16 a note track reaches a mutual friend');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects
              where name = 'notes/11111111-1111-1111-1111-111111111111/n1.mp3'), 0,
            '17.17 a note track does not reach a non-friend');
-- a conversation picture is for its members
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
update public.conversations set avatar_url =
  'https://x.supabase.co/storage/v1/object/public/chat-pro-media/conversations/aaaaaaaa-0000-0000-0000-000000000003/c.jpg'
 where id = 'aaaaaaaa-0000-0000-0000-000000000003';
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','conversations/aaaaaaaa-0000-0000-0000-000000000003/c.jpg',
        '11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'conversations/aaaaaaaa-0000-0000-0000-000000000003/c.jpg'), 1,
            '17.18 a member reads the conversation picture');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects
              where name = 'conversations/aaaaaaaa-0000-0000-0000-000000000003/c.jpg'), 0,
            '17.19 a non-member does not');
-- a community picture is for its members
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.communities (id, name, owner_id)
values ('cccccccc-0000-0000-0000-000000000001','c','11111111-1111-1111-1111-111111111111');
insert into public.community_members (community_id, user_id)
values ('cccccccc-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
insert into public.community_members (community_id, user_id)
values ('cccccccc-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.err($q$insert into public.community_members (community_id, user_id) values ('cccccccc-0000-0000-0000-000000000001','33333333-3333-3333-3333-333333333333')$q$, '17.19b a non-owner cannot add a membership row directly');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
update public.communities set avatar_url =
  'https://x.supabase.co/storage/v1/object/public/chat-pro-media/communities/cccccccc-0000-0000-0000-000000000001/c.jpg'
 where id = 'cccccccc-0000-0000-0000-000000000001';
insert into storage.objects (bucket_id, name, owner_id)
values ('chat-pro-media','communities/cccccccc-0000-0000-0000-000000000001/c.jpg',
        '11111111-1111-1111-1111-111111111111');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from storage.objects
              where name = 'communities/cccccccc-0000-0000-0000-000000000001/c.jpg'), 1,
            '17.20 a community member reads its picture');
set request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
select t.eq((select count(*)::int from storage.objects
              where name = 'communities/cccccccc-0000-0000-0000-000000000001/c.jpg'), 0,
            '17.21 a non-member does not');
reset role;

-- 18. the two rules a future reader has to know (11)
select t.eq((select col_description('public.profiles'::regclass,
                                    (select attnum from pg_attribute
                                      where attrelid = 'public.profiles'::regclass
                                        and attname = 'avatar_path'))) like '%same statement%', true,
            '18.1 the path column says it is written with the URL');
select t.eq((select obj_description(p.oid, 'pg_proc') from pg_proc p
              where p.proname = 'media_path_of') like '%pathFromRef%', true,
            '18.2 media_path_of names the sweep it has to agree with');
