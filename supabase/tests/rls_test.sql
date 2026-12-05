-- Run after: supabase/tests/00_mock_supabase.sql, supabase/schema.sql and both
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
insert into public.messages (conversation_id, sender_id, body) values
 ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222','hello from bob'),
 ('aaaaaaaa-0000-0000-0000-000000000002','33333333-3333-3333-3333-333333333333','hello from carol');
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
select t.eq((select count(*)::int from public.profiles), 0, '2.1 anon reads no profiles');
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
select t.eq((select count(*)::int from public.profiles where id = 'user_2abcDEF'), 0, '3.1 Clerk-era profile is invisible');
select t.eq((select count(*)::int from public.profiles), 5, '3.2 signed-in user sees the uuid directory');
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
select t.err($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000002','11111111-1111-1111-1111-111111111111','x')$q$, '4.3 cannot write into a conversation with a non-friend');
select t.eq((select count(*)::int from public.conversations where id = 'aaaaaaaa-0000-0000-0000-000000000002'), 1, '4.4 existing non-friend conversation stays visible to members');
insert into public.conversations (id, kind, created_by) values ('aaaaaaaa-0000-0000-0000-000000000009','direct','11111111-1111-1111-1111-111111111111');
select t.affect($q$insert into public.conversation_members (conversation_id, user_id) values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111')$q$, 1, '4.5 creator adds themself');
select t.affect($q$insert into public.conversation_members (conversation_id, user_id) values ('aaaaaaaa-0000-0000-0000-000000000009','22222222-2222-2222-2222-222222222222')$q$, 1, '4.6 creator adds a mutual friend');
select t.err($q$insert into public.conversation_members (conversation_id, user_id) values ('aaaaaaaa-0000-0000-0000-000000000009','33333333-3333-3333-3333-333333333333')$q$, '4.7 creator cannot add a non-friend');
select t.affect($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000009','11111111-1111-1111-1111-111111111111','hi')$q$, 1, '4.8 message to a mutual friend is allowed');
select t.err($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000009','22222222-2222-2222-2222-222222222222','spoof')$q$, '4.9 cannot send a message as someone else');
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
select t.err($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','x')$q$, '5.3 a blocked pair cannot message');
select t.err($q$insert into public.relay_messages (to_id, from_id, ct, iv) values ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','c','i')$q$, '5.4 a blocked pair cannot call');
select t.eq((select count(*)::int from public.stories where id = 'bbbbbbbb-0000-0000-0000-000000000002'), 0, '5.5 a blocked friend''s contacts-audience story disappears');
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
select t.eq((select count(*)::int from public.blocks where owner_id = '11111111-1111-1111-1111-111111111111'), 0, '5.6 the blocked user cannot see the block');
select t.eq((select count(*)::int from public.blocks where owner_id = '22222222-2222-2222-2222-222222222222'), 1, '5.6b the blocker still sees their own block rows');
select t.eq(public.mutual_friends('11111111-1111-1111-1111-111111111111'), false, '5.7 friendship reads false from the blocked side too');
select t.err($q$insert into public.contacts (owner_id, peer_id, status) values ('22222222-2222-2222-2222-222222222222','11111111-1111-1111-1111-111111111111','requested_out')$q$, '5.8 a blocked user cannot send a friend request');
select t.err($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222','x')$q$, '5.9 the blocked user cannot message either');
set request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
delete from public.blocks where target_id = '22222222-2222-2222-2222-222222222222';
select t.eq(public.mutual_friends('22222222-2222-2222-2222-222222222222'), true, '5.10 unblocking restores the friendship');
select t.affect($q$insert into public.messages (conversation_id, sender_id, body) values ('aaaaaaaa-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111','back')$q$, 1, '5.11 messaging works again after unblock');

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
select t.affect($q$select public.like_instant('cccccccc-0000-0000-0000-000000000001')$q$, 1, '7.1 like_instant runs for a signed-in user');
select t.eq((select like_count from public.instants_posts where id = 'cccccccc-0000-0000-0000-000000000001'), 1, '7.2 like_count incremented');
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
select t.eq((select count(*)::int from storage.objects), 1, '8.1 media is readable without signing in');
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
select t.eq((select count(*)::int from public.profiles where email <> ''), 0, '9.5 no profile row carries an email');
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
