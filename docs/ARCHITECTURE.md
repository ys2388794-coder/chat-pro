CHAT PRO — ZERO-COST SYSTEM ARCHITECTURE (v1.0)
===============================================

Goal: every component runs on a free tier, needs NO credit card / Visa, and
the developer never pays the $25 Google Play fee.

1. HIGH-LEVEL DIAGRAM
---------------------

 ┌───────────────────────────── USER DEVICES (the "real" database) ─────────────────────────────┐
 │                                                                                              │
 │  Flutter App  (Android 32/64-bit APK · iOS · Windows · Web)                                  │
 │  ┌────────────┐  ┌──────────────────┐  ┌──────────────────┐  ┌──────────────────────────┐    │
 │  │ Liquid     │  │ E2EE engine      │  │ Local-first DB   │  │ Security layer           │    │
 │  │ Glass UI   │  │ X25519 + AES-GCM │  │ SQLite (drift)   │  │ App PIN · Chat Lock ·    │    │
 │  │ Dark/Light │  │ (client-side)    │  │ messages, media, │  │ biometrics · TOTP 2FA    │    │
 │  │ AR/EN RTL  │  │ keys in Keystore │  │ stars, pins,     │  │ (flutter_secure_storage) │    │
 │  └────────────┘  └────────┬─────────┘  │ nicknames,streaks│  └──────────────────────────┘    │
 │                           │ ciphertext └──────────────────┘                                  │
 └───────────────────────────┼──────────────────────────────────────────────────────────────────┘
                             │ only encrypted blobs / signaling ever leave the device
        ┌────────────────────┼─────────────────────────────────────────────┐
        │                    ▼                                             │
        │  FIREBASE SPARK PLAN (no card)                                   │
        │  • Auth  (Google + Email/Password)                               │
        │  • Firestore  =  *temporary relay queue* + WebRTC signaling      │
        │       relay/{uid}/inbox/*   ← ciphertext, DELETED after delivery │
        │       signals/{uid}/inbox/* ← SDP/ICE, deleted after use         │
        │       users, usernames, contacts, groups, communities (metadata) │
        │  • Security Rules  (firestore.rules)                             │
        └──────────────────────────────────────────────────────────────────┘
                             ▲
                             │ offer / answer / ICE via Firestore
                             ▼
        ┌──────────────────────────────────────────────────────────────────┐
        │  WebRTC P2P DATA CHANNELS (free STUN: stun.l.google.com:19302)   │
        │  • photos, long videos, APK/ZIP/PDF, voice, screen sharing       │
        │  • chunked (16 KB) with resume · nothing stored on any server    │
        │  • sender offline? file waits in sender's device, recipient is   │
        │    notified through the 1 KB relay message "file ready"          │
        └──────────────────────────────────────────────────────────────────┘

        ┌──────────────────────────┐   ┌──────────────────────────────────┐
        │ GITHUB (private repo)    │   │ VERCEL HOBBY (free)              │
        │ Actions → build_apk.yml  │──▶│ Next.js / Flutter-Web landing    │
        │  • universal APK (Set A) │   │ + "Download APK" button          │
        │  • split ABI APKs (Set B)│   │ + custom domain (free)           │
        │    armeabi-v7a (32-bit)  │   │ + this repo's Postgres-backed    │
        │    arm64-v8a  (64-bit)   │   │   web edition (src/)             │
        │    x86_64                │   └──────────────────────────────────┘
        │  • Windows .zip, Web     │
        │  • GitHub Releases = APK │   ← replaces Google Play ($25 avoided)
        └──────────────────────────┘

        FREE OPTIONAL APIs (user supplies own key, stored only on device)
        • AI: Google AI Studio (Gemini) · Groq (Llama/Kimi) · OpenRouter ":free"
              models (DeepSeek, Llama, Qwen) · Hugging Face Inference
        • GIFs: GIPHY (free beta key)      • Music preview: YouTube/Spotify embeds


2. WHY THE COST STAYS AT $0
---------------------------

| Concern            | Typical paid approach     | Chat Pro approach (free)                                      |
|--------------------|---------------------------|---------------------------------------------------------------|
| Message storage    | Cloud DB grows forever    | Messages live in on-device SQLite; Firestore holds them only  |
|                    |                           | until the recipient acks, then the client DELETEs the doc     |
| Media storage      | S3 / Firebase Storage     | NO cloud storage. WebRTC P2P data channels. (Firebase Storage |
|                    | (needs Blaze + card)      | now requires the paid Blaze plan, so it is deliberately       |
|                    |                           | NOT used.)                                                    |
| Push / realtime    | Paid push infra           | Firestore snapshot listeners (+ FCM, free, no card)           |
| Play Store         | $25 one-time              | GitHub Releases / Vercel download page, sideload APK          |
| CI/CD              | Codemagic / Bitrise paid  | GitHub Actions free minutes (private repo: 2,000 min/month)   |
| Hosting            | VPS                       | Vercel Hobby                                                  |
| AI                 | OpenAI billing            | BYO free-tier key, routed directly device → provider          |
| SMS 2FA            | Paid (Blaze)              | TOTP 2FA generated on-device (`otp` package) — no SMS         |

3. FIRESTORE FREE-QUOTA BUDGET (Spark: 50k reads · 20k writes · 20k deletes per day · 1 GiB)
-------------------------------------------------------------------------------------------

Per delivered 1-on-1 message:  1 write (sender) + 1 read (recipient listener) + 1 delete (ack).
→ ceiling ≈ 20,000 messages / day across ALL users (the writes quota).

Cost-reduction rules baked into the client:
  1. Online-online pairs open a WebRTC data channel and send text P2P → 0 Firestore ops.
     Firestore relay is used ONLY when the peer is offline.
  2. Batch ack-deletes with `WriteBatch` (up to 500 per commit).
  3. One snapshot listener per user (`relay/{uid}/inbox`) – never per chat.
  4. Profiles/avatars cached locally (24h TTL); never re-read on each screen.
  5. Presence ("last seen/typing") is sent over the P2P channel, never written to Firestore.
  6. Group fan-out: one doc in `groups/{gid}/queue` (not N inbox writes); members delete
     their own `acks` marker; a scheduled client sweep removes fully-acked docs.
  7. Communities (up to 5,000) use `members/{uid}` docs (NOT an array → avoids the 1 MiB
     doc limit); announcement channels are 1 write, N cached reads.
  8. Soft quota guard: the app counts its own daily ops and degrades to "P2P only"
     mode at 80% of the free quota.

4. END-TO-END ENCRYPTION FLOW
----------------------------

  Registration  → device generates X25519 identity key pair.
                  private key  → Android Keystore / iOS Keychain (flutter_secure_storage)
                  public key   → users/{uid}.identityKey
  Send          → sharedSecret = X25519(myPriv, theirPub)
                  key = HKDF-SHA256(sharedSecret, info="chatpro-v1")
                  ciphertext = AES-256-GCM(key, random 96-bit nonce, plaintext)
                  write {from, ct, iv, ts, type} to relay/{theirUid}/inbox
  Receive       → listener fires → decrypt → insert into local SQLite →
                  batch-delete the relay doc.
  Server sees   → sender uid, recipient uid, timestamp, ciphertext size. Nothing else.
  (Production upgrade path: swap in Double Ratchet / Signal protocol for forward secrecy.)

5. 2FA & APP LOCK
-----------------

  • TOTP secret created on device, shown as QR, verified locally; the secret is stored
    AES-encrypted in `users/{uid}/private/security` (encrypted with a key derived from
    the master password) so a new device can re-enrol.
  • App PIN / master password: PBKDF2/Argon2 hash in secure storage; biometrics via local_auth.
  • Locked Chats: per-chat flag in local SQLite; hidden from list & notifications until unlocked.

6. VERSION ROADMAP → FEATURES
-----------------------------

  V1.0  Foundation: Liquid Glass theme, Auth, E2EE 1-on-1, PIN lock, Chat Lock, pins, stars,
        GitHub Actions APK.                                          ← THIS REPO (Flutter scaffold + web edition)
  V2.0  Voice/video notes, View Once/Twice, files over WebRTC, WhatsApp .txt importer,
        Stories, Notes, Sticker maker, GIFs, avatars.
  V3.0  Rich profiles, links hub, mood, nicknames, favorites, groups, Instants feed.
  V4.x  Communities, AI hub, streaks, scheduled msgs, live location, screen share,
        widgets, AR/EN, Vercel web.

7. HONEST FREE-TIER CAVEATS
---------------------------

  • Firebase Storage / Phone-SMS auth / Identity-Platform MFA need Blaze → avoided.
  • Vercel Hobby is for non-commercial use.
  • Sideloaded APKs: users must allow "install unknown apps"; Play Protect may warn.
  • iOS installs require a Mac/Apple developer account to sign — iOS builds are produced
    unsigned in CI for developers who own one; most users will use the Web/PWA build.
  • Scheduled messages and Live Location while the app is closed rely on OS background
    limits (WorkManager); delivery is best-effort without a paid server.
