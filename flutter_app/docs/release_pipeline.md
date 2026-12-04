# Release pipeline: how to gate and ship a build

Everything here runs through the GitHub web UI on a signed-in session. There is
no git client and no local Flutter SDK in the agent sandbox, so CI is the only
compiler.

## 1. Apply a change series

- Patches are repo-root relative (a/flutter_app/...). Verify each one with
  git apply --check -p1 against a fresh tarball of release/4.1.2 before shipping.
- Generate an apply-series workflow: base64 payloads, an ORDER list, and a
  marker commit at .release-series/<id>. Upload it to main/.github/workflows
  through /upload/main/.github/workflows. The upload page prefixes the file
  name (1-apply-series-14.yml); that is harmless, the workflow name field is
  what the Actions UI shows.
- Dispatch it from main with target_branch=release/4.1.2 and
  source_ref=release/4.1.1, series empty (all embedded) or one id.
- Read the run summary. It must say "applied: <id>" AND "pushed" with the new
  branch commit. If "pushed" is missing, the push failed and the branch is
  unchanged: fix the cause and re-dispatch. Re-dispatch is safe, an applied
  series is skipped by its marker.
- A series cannot touch .github/workflows/*: GITHUB_TOKEN is refused permission
  to modify workflow files, so the run applies the patch and then fails at the
  push. Edit workflow files on the branch through the web editor instead
  (/edit/release/4.1.2/.github/workflows/<file>), which commits with the user's
  own token.

## 2. Gate it

- Workflow 4-test-412-final.yml is registered on main and checks out
  release/4.1.2 explicitly. Actions -> that workflow -> Run workflow, branch
  main.
- Green means all of: run status Success, the Analyze Flutter app step passed,
  the step summary says "unit tests exit 0", the tail shows +129 ~1, and there
  is no "failing tests" section. Do not infer green from a partial log.

## 3. Dispatch the pre-release build

- Workflow build_apk.yml, dispatched from branch release/4.1.2. The branch copy
  is the one that carries the current tag settings.
- It publishes tag chat-pro-build-4.1.3, name "Chat Pro 4.1.2 (pre-release,
  build 4.1.3)", prerelease true, make_latest false, and
  target_commitish: release/4.1.2 so the tag sits on the branch commit instead
  of main's head.
- It takes 12-15 minutes. A failure inside Gradle plugin resolution
  ("Repository Gradle Central Plugin Repository is disabled due to earlier
  error", "Could not resolve org.jetbrains.kotlin:kotlin-stdlib:2.3.20") has
  been transient: re-dispatch the same commit once before pinning anything.

## 4. Verify the artifact before anyone gets the URL

Download app-arm64-v8a-release.apk and check:

- byte size and sha256 match the numbers on the release page;
- unzip -o app.apk lib/arm64-v8a/libapp.so -d out, then
  strings -a out/lib/arm64-v8a/libapp.so:
  - ezepzqjthtlforvvghzj.supabase.co present (6x), an anon JWT with
    "role":"anon", and no service_role;
  - 4.1.2 strings present ("Live frame rate", "View the security code");
  - no end-to-end encryption claims: no "end-to-end encrypted", no
    "END-TO-END ENCRYPTED", no Arabic string containing "مشف".

## 5. Latest

chat-pro-build-122 stays Latest until the user confirms the new build installs
and runs on his device. Promotion is a separate deliberate step; nothing in
this pipeline flips make_latest.
