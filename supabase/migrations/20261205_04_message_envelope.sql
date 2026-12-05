-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: sealed message bodies.                          (PHASE 1: NOT APPLIED)
--
-- The app encrypts one-to-one text on the device and stores the sealed
-- envelope as the message body: `e2ee:v1:` followed by base64 of the sealed
-- payload. Anything without that prefix is legacy (or intentionally plain)
-- text and is read back untouched.
--
-- WHAT THIS DOES
--   * nothing to the data: no column changes type, no row is rewritten.
--   * adds one CHECK that only constrains rows that CLAIM to be sealed, so a
--     corrupted or half-written envelope cannot be stored, while legacy
--     plaintext, empty attachment bodies, group text and the "peer has no key
--     yet" plain path keep working.
--
-- WHY THE COLUMN IS ALREADY SUFFICIENT
--   messages.body is `text`: no length cap, no varchar(n), no trim, no CHECK.
--   A sealed body is about 1.8x the plaintext (base64 of a payload that is
--   itself base64), so a 4 KB message stores around 7.4 KB and a 16 KB one
--   around 29 KB, far inside what text holds. Nothing in the client truncates
--   it either: the Drift cache column is a plain TEXT column and no send or
--   read path takes a substring of the body. The suite asserts that a 16 KB
--   sealed body round-trips byte-identical.
--
-- WHAT IT DELIBERATELY DOES NOT DO
--   * No column-level encryption with a server-held key. That adds no
--     protection over the storage engine's at-rest encryption, and it would
--     break the client scheme by making the server able to read bodies.
--   * No blanket "every body must start with e2ee:v1:" constraint. It cannot
--     be true today: legacy rows are plaintext by design, attachments carry an
--     empty body with their caption in metadata, group chats are plaintext,
--     and a message to a peer who has published no key is sent as plain text
--     on purpose (a message that silently vanishes is worse than one that
--     arrives unprotected). Such a constraint would reject all of those.
--
-- ORDER: after 20261205_02_rls_policies.sql.
-- ROLLBACK: alter table public.messages drop constraint messages_body_envelope_format;
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- NOT VALID: existing rows are not scanned or rewritten, but every new or
-- updated row is checked. No row can violate this today, because no sealed
-- body has been written yet; the first one is checked on insert.
--
-- It only bites when the body already starts with the prefix, so an empty
-- attachment body, a caption, or a legacy row passes untouched. A plain
-- message that happened to begin with the exact literal `e2ee:v1:` would be
-- rejected rather than stored as an unopenable envelope, which is the failure
-- we want: loud, not silent.
alter table public.messages
  add constraint messages_body_envelope_format
  check (
    body not like 'e2ee:v1:%'
    or (body ~ '^e2ee:v1:[A-Za-z0-9+/]+={0,2}$' and char_length(body) >= 24)
  ) not valid;

-- Verify before validating (this must return 0 rows):
--   select count(*) from public.messages
--    where body like 'e2ee:v1:%'
--      and (body !~ '^e2ee:v1:[A-Za-z0-9+/]+={0,2}$' or char_length(body) < 24);
-- Then, once that is 0 and the app is writing sealed bodies:
--   alter table public.messages validate constraint messages_body_envelope_format;

commit;
