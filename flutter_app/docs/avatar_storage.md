# Avatar storage

Bucket: `chat-pro-media` (already used for chat media, see
`lib/core/storage/supabase_storage_service.dart`). Public read, public URLs.

Path scheme: `avatars/<profile uid>/<epoch_ms>_avatar.jpg`. JPEG, longest edge 512 px, quality 85.
The public URL is written to `profiles.avatar_url`; emoji values remain valid.

## Policy SQL (apply in the Supabase SQL editor)

The app signs in with Clerk and talks to Supabase with the anon key, so today
`auth.uid()` is null and nothing can prove "own object only". Run the policies
below only after Clerk is connected to Supabase as a third-party auth provider
and the client passes the Clerk session token (`Supabase.initialize(accessToken: ...)`).
Applying them before that will make every upload fail.

```sql
-- public read of avatars
create policy "avatars are public"
  on storage.objects for select
  using (bucket_id = 'chat-pro-media' and (storage.foldername(name))[1] = 'avatars');

-- a user may write only inside avatars/<their own id>/
create policy "users write own avatar"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'chat-pro-media'
    and (storage.foldername(name))[1] = 'avatars'
    and (storage.foldername(name))[2] = (auth.jwt() ->> 'sub')
  );

create policy "users replace own avatar"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'chat-pro-media'
    and (storage.foldername(name))[1] = 'avatars'
    and (storage.foldername(name))[2] = (auth.jwt() ->> 'sub')
  );
```

## Current state

`supabase/schema.sql` ships public read plus anon insert/update/delete on this bucket, so
any holder of the anon key can overwrite or delete any object. Uploads work today because of
that. This change does not widen it and does not fix it; the policies above are the fix, to be
applied together with the Clerk token wiring.
