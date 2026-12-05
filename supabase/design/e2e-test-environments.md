# Running the auth / friends-only tests (environment contract)

Two different kinds of test, and only one of them needs Supabase.

| Suite | File | Needs | Has it run? |
|---|---|---|---|
| SQL policies | `supabase/tests/rls_test.sql` | a plain Postgres | yes, 101 assertions green on local Postgres 16 |
| API e2e | `flutter_app/test/supabase_e2e_test.dart` | a real Supabase stack (Auth + REST + RLS) | no |
| Device e2e | `flutter_app/integration_test/auth_e2e_test.dart` | the same stack, plus a device/emulator and the `username-signin` function | no |

A green Dart gate means the branch compiles and the unit suite passes. It says
nothing about either e2e suite. Do not describe the branch as e2e-tested until
one of them has actually run.

## Enable contract

`E2E_RUN` is read with `String.fromEnvironment`, not `bool.fromEnvironment`,
because `bool.fromEnvironment` only understands the literals `true`/`false` and
would read `E2E_RUN=1` as false. Accepted values: `1` or `true`
(case-insensitive).

- **`E2E_RUN` unset** - the suite skips, and the skip reason says why. This is
  the default for a normal `flutter test`.
- **`E2E_RUN` set but `SUPABASE_URL`/`SUPABASE_ANON_KEY` missing** - the test
  body fails with "preflight failure, not a skipped test". A run that was asked
  for never reports green without doing anything.
- **`E2E_RUN` set and configured** - the suite runs.

For the emulator workflow, the preflight belongs in the workflow as well, so a
missing environment is loud instead of a green skipped step:

```yaml
- name: Preflight for the auth e2e
  run: |
    if [ -z "${E2E_RUN:-}" ] || [ -z "${SUPABASE_URL:-}" ] || [ -z "${SUPABASE_ANON_KEY:-}" ]; then
      echo "::error::Auth e2e BLOCKED: no disposable Supabase environment configured (E2E_RUN, SUPABASE_URL, SUPABASE_ANON_KEY). This job does not prove the auth flow."
      exit 1
    fi
```

## What any environment must satisfy

- The migrations `20261205_01_identity_supabase_auth.sql` and
  `20261205_02_rls_policies.sql` applied, on top of `supabase/schema.sql`.
- `auth.email.enable_confirmations` off, or `signUp` returns no session and the
  tests cannot sign in.
- The `username-signin` function deployed and reachable (device e2e only).
- An anon key. No service-role key is used by either suite.
- Disposable: the suites create accounts and rows. The anon key cannot delete
  auth users, so accounts accumulate. Do not point them at the production
  project.

## Option A - local Supabase stack (free, no hosted project)

`supabase start` runs Postgres, Auth, REST, Storage and Realtime locally. The
Supabase docs state local development is free and does not consume project
quota, and that it needs a Docker-compatible container runtime (Docker Desktop,
OrbStack, Rancher Desktop, Podman). `auth.email.enable_confirmations` defaults
to `false` locally, which is what the tests need.

```sh
# once, in the repo root: the repo has no supabase/config.toml yet
supabase init

supabase start                       # prints the API URL and the anon key
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -f supabase/schema.sql
for f in supabase/migrations/2026*.sql; do
  psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -f "$f"
done

supabase functions serve username-signin   # needed by the device e2e only

flutter test test/supabase_e2e_test.dart \
  --dart-define=E2E_RUN=1 \
  --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
  --dart-define=SUPABASE_ANON_KEY=<anon key from `supabase status`>
```

For an Android emulator the host is `10.0.2.2`, so
`SUPABASE_URL=http://10.0.2.2:54321`.

Two gaps in the repo that this exposes, both separate decisions:

1. There is no `supabase/config.toml`, so `supabase init` is a prerequisite (it
   creates one; commit it or ignore it).
2. `supabase db reset` applies `supabase/migrations` only. The base schema lives
   in `supabase/schema.sql`, which is not a migration, so a reset alone gives
   you the auth changes without the tables. Either apply `schema.sql` first, as
   above, or move the base schema into a migration.

Neither suite can be run in my sandbox: it has no Docker runtime, no Supabase
CLI and no Flutter SDK.

## Option B - a disposable hosted project

Works the same way and needs the same checklist, but creating a hosted project
is a live action nobody has approved, and the free tier's limits (email rate
limits, project pausing) make it a worse target than a local stack. Not
recommended while Option A covers the same ground.
