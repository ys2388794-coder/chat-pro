// Chat Pro — AI assistant proxy (free-tier friendly).
// Provider priority: Groq (GROQ_API_KEY) -> OpenRouter (OPENROUTER_API_KEY)
// -> Gemini (GEMINI_API_KEY). All keys are server-side Supabase secrets:
//   supabase secrets set GROQ_API_KEY=... OPENROUTER_API_KEY=... GEMINI_API_KEY=...
// Deploy: supabase functions deploy ai-chat
//
// Knowledge: APP_KNOWLEDGE below is the assistant's only source of truth about
// Chat Pro. It was written from the app's real screens, not from a roadmap.
// Memory: a signed-in person's turns are stored in public.ai_assistant_messages
// (service role only) and replayed with the next message, so the conversation
// never restarts. The picture of the person comes from their own profile row
// and their own activity counts, and nothing else.
//
// POST { prompt: string, history?: {role, text}[] } -> { text, provider, memory }

type Turn = { role: string; text: string };

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const MEMORY_TURNS = 24; // 12 exchanges replayed
const MEMORY_DAYS = 30; // older turns are dropped
const MAX_TURN = 4000;
const MAX_PROMPT = 4000;

const APP_KNOWLEDGE = `CHAT PRO — what the app actually has

Chat Pro is a chat and social app for Android, in English and Arabic (choosing Arabic flips the whole layout right to left). Its look is "Dark Trust": a dark editorial theme with real liquid glass on the bottom dock and the message input bar only.

The bottom dock has five tabs: Chats, Groups, Calls, Search (find friends) and Profile, and a horizontal swipe moves between them.

CHATS
- The chat list header shows your avatar, the name "Chat Pro" and your @handle, next to five buttons. Below it is one field, "Search or ask anything": typing there searches your chats, and pressing enter on a word (not starting with @) opens this assistant with that word; starting with @ searches the global @username directory.
- "New chat" (the floating button) opens Find Friends: search by @username, phone or contacts, then send a friend request. Chats are friends-only; there is no message-requests inbox, friend requests live in Find Friends.
- Long-press a chat for Archive chat / Unarchive chat, and Mute notifications (8 hours, 1 week, always).
- The header menu holds Locked chats (a vault of locked chats, opened with your master PIN) and Settings.
- Pull to refresh works on the chat list, Calls, Groups and Instants, and a slow server read times out after 12 seconds instead of hanging.
- Starred Messages is a screen listing the messages you starred.
- "Communities & Groups" opens a hub for Communities and Groups. Statuses sit at the top of the Groups tab behind a status strip, and the Status page opens from there.

INSIDE A CHAT
- Text, replies, voice notes (hold to record, lock to keep recording, waveform), photos from the gallery or the camera, "Photo, view once" and "Photo, view twice" (they expire after the allowed number of views), a sticker or GIF, a document or file, and "Share location" (sends your current location).
- Scheduled messages: write the message and pick the time it goes out.
- Typing indicator, and sent / delivered states.
- Voice and video calls from the thread's call buttons (peer to peer, end-to-end encrypted).
- Contact info (tap the name at the top) holds: Chat lock (hide this chat on this device), Media, links and docs, Manage storage, Security code (compare it with the other person to verify encryption), Share contact, Mute notifications, Mute calls, Clear chat, Delete chat, Block, Report, a private nickname, the Close Friend flag, and the chat streak (days in a row you both messaged).
- Direct chats are end-to-end encrypted, and the security code is how you check that.

INSTANTS
- Instants is not a tab. It is a popup opened from the app bar on the Chats screen: one post at a time, with a reaction bar, and the viewed state is kept on the device.

CALLS
- Call history (voice and video, missed, duration), New call to pick a contact, search by name or username, and favourites first (close friends show up first).

PROFILE
- Your card: avatar, cover, display name, @username, bio, mood emoji, education, work, location, phone, a social links hub (up to nine platforms), and a favourites showcase (artists, books, authors, songs with Spotify or YouTube links).
- Each part has its own visibility: Mutual contacts only, or Only me.
- Edit profile (crop the photo, pick an avatar style including a 3D / illustrated one), Share profile, Add to story, and the streak with your best contact.

NOTES (24 hours)
- A note is short text with a mood emoji, an optional song (title, artist) and colours, shown at the top of your chats and in the home-screen widget.
- Audience is Friends or Close friends, and it expires after 24 hours.
- People can react to a note and reply to it, and a reply opens a chat.
- Some note extras (GIF search, place, custom bubble styles) still need a server update, so they are not fully available; Spotify linking and "original audio" are marked coming soon in the app.

STORIES (24 hours)
- Photo story, video story, or text status, posted from the Status page that opens off the status strip at the top of the Groups tab, with an audience of My Contacts or Only With… (specific people).
- You can see who viewed it, save it to the gallery, and reply to someone's story.

GROUPS AND COMMUNITIES
- Groups: up to 256 members, with roles (owner, admin, member; you can make someone admin or remove that), and shared media in the group info.
- Communities ("Mega-Community"): up to 5,000 members, a topic / rules line, and sub-channels.

SETTINGS (chat list header menu, then Settings)
- Account: switch account, add another local account, GIPHY API key for GIF search.
- Privacy: Close friends, the people who see your private notes and 24-hour stories.
- Security: app master PIN or password (at least 4 characters, protects the app and locked chats), Biometric unlock (fingerprint or face), Two-step verification with an authenticator app (scan the QR in Google Authenticator or Authy, then enter the 6-digit code).
- Profile: opens your profile.
- Chats > Appearance: theme (System or Dark, there is no light theme) and Sync widgets now for the home-screen widgets.
- Notifications: Mute all incoming calls.
- Storage and data: used space on this device, Clear temporary media cache, Export local SQLite backup (not encrypted), and Migration (move your history to a new device over Wi-Fi with a QR code, or import an exported WhatsApp .txt history).
- App language: English or العربية.
- Help and feedback: where the Built-in assistant row lives.

GLASS AND PERFORMANCE
- The glass is real refraction on the bottom dock and the input bar, not a gradient. The app chooses the effect tier itself for the device it is running on, and a small chip on the dock says when it dropped a tier. There is no setting for it.

THIS ASSISTANT
- You are the Built-in assistant, pinned in the Chats tab and reachable from the search field or from Settings > Help and feedback > Built-in assistant.
- You help with two things: using Chat Pro (where a control is, how to do something), and general help (drafting, translating, summarising, planning, explaining).
- You cannot read the content of the person's messages, contacts, or anyone else's activity, and you cannot change a setting, send a message, or act inside the app for them. You explain; they tap.`;

const ANSWER_RULES = `HOW TO ANSWER
- The earlier messages of this conversation are in front of you, including messages from an earlier visit. They are your memory of this person: when they refer to something they asked before, or ask what they asked, answer from those messages instead of saying you do not remember. You have nothing beyond the turns given to you; if they mention something that is not there, say plainly that you cannot see it.
- Answer in the language of their newest message, not the language of the earlier turns: if they switch from Arabic to English, switch with them, and the other way round. If they wrote Egyptian Arabic, answer in Egyptian Arabic. Keep control names as the app shows them (English labels stay English, Arabic labels stay Arabic) and say which screen the control is on.
- For a "how do I" question, give the shortest path as ordered steps with the exact labels, then stop. No preamble and no feature tour.
- Only describe what is in the list above. If they ask about something that is not there (polls, reactions on chat messages, editing a sent message, disappearing-message timers, forwarding a message, a web or iPhone version, message translation, a message-requests inbox, Spotify linking), do not pretend it exists and do not invent a menu path. Say plainly that you are not sure this version has it, that you would rather not guess, and point to the screen where it would live or to Settings > Help and feedback.
- Never invent a menu name, a button or a path. If you cannot place it, say so.
- Never claim you did something in the app, and never claim to see their chats or other people's activity.
- If a question could mean two different screens, ask one short question first.
- Be brief: two to six lines for most answers.`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  let body: { prompt?: string; history?: Turn[] };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const prompt = String(body.prompt ?? "").trim().slice(0, MAX_PROMPT);
  if (!prompt) return json({ error: "empty_prompt" }, 400);
  const clientHistory = Array.isArray(body.history) ? body.history.slice(-10) : [];

  // Who is asking? A signed-in app sends its Supabase JWT with the call.
  const uid = await resolveUserId(req);
  const memory = uid ? await loadMemory(uid) : null;
  const person = uid ? await describePerson(uid) : "";

  const system = [
    "You are the built-in assistant inside Chat Pro, a chat and social app.",
    "",
    APP_KNOWLEDGE,
    "",
    ANSWER_RULES,
    "",
    person || "You do not know who this person is beyond this conversation: you could not read a profile, so do not guess their name or what they use.",
    "",
    "Reminder: reply in the language of the person's newest message, even when the earlier messages are in a different language.",
  ].join("\n");

  // Server memory wins when we have it; a signed-out caller falls back to the
  // history the app itself sends.
  const turns: Turn[] = memory && memory.length > 0
    ? memory
    : clientHistory.map((t) => ({
      role: t.role === "model" || t.role === "assistant" ? "assistant" : "user",
      text: String(t.text ?? "").slice(0, 2000),
    }));

  const messages = [
    { role: "system", content: system },
    ...turns.map((t) => ({ role: t.role, content: t.text })),
    { role: "user", content: prompt },
  ];

  const groqKey = Deno.env.get("GROQ_API_KEY");
  const openRouterKey = Deno.env.get("OPENROUTER_API_KEY");
  const geminiKey = Deno.env.get("GEMINI_API_KEY");

  let text = "";
  let provider = "";

  // Each provider is genuinely tried in turn: a throw, a non-2xx answer or an
  // empty reply moves on to the next configured one instead of ending the
  // request, so a single provider's bad day is not the assistant's bad day.
  if (!groqKey && !openRouterKey && !geminiKey) {
    return json({ error: "assistant_not_configured" }, 503);
  }

  if (groqKey) {
    try {
      const answer = await openAiCompatible(
        "https://api.groq.com/openai/v1/chat/completions",
        groqKey,
        Deno.env.get("GROQ_MODEL") ?? "openai/gpt-oss-120b",
        messages,
      );
      if (answer) {
        text = answer;
        provider = "groq";
      }
    } catch {
      // Falls through to the next provider.
    }
  }

  if (!text && openRouterKey) {
    try {
      const answer = await openAiCompatible(
        "https://openrouter.ai/api/v1/chat/completions",
        openRouterKey,
        Deno.env.get("OPENROUTER_MODEL") ?? "meta-llama/llama-3.3-70b-instruct:free",
        messages,
      );
      if (answer) {
        text = answer;
        provider = "openrouter";
      }
    } catch {
      // Falls through to the next provider.
    }
  }

  if (!text && geminiKey) {
    try {
      const answer = await geminiCompatible(geminiKey, system, turns, prompt);
      if (answer) {
        text = answer;
        provider = "gemini";
      }
    } catch {
      // No provider left; answered below.
    }
  }

  if (!text) return json({ error: "assistant_unavailable" }, 502);

  if (uid && text) {
    // Best effort: a failed write must never lose the answer.
    await saveTurns(uid, prompt, text);
  }

  return json({
    text,
    provider,
    memory: { turns: turns.length, profile: Boolean(person) },
  });
});

async function openAiCompatible(url: string, key: string, model: string, messages: unknown) {
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
    body: JSON.stringify({ model, messages, temperature: 0.4, max_tokens: 900 }),
  });
  if (!res.ok) throw new Error("upstream");
  const data = await res.json();
  const text = data?.choices?.[0]?.message?.content ?? "";
  if (!text) throw new Error("empty");
  return text as string;
}

/// Gemini speaks its own shape: the system prompt rides in systemInstruction
/// and the turns are `contents`. Same prompt and turns as the other providers.
async function geminiCompatible(
  key: string,
  system: string,
  turns: Turn[],
  prompt: string,
): Promise<string> {
  const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-2.0-flash";
  const contents = [
    ...turns.map((t) => ({ role: t.role === "assistant" ? "model" : "user", parts: [{ text: t.text }] })),
    { role: "user", parts: [{ text: prompt }] },
  ];
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${key}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: system }] },
        contents,
        generationConfig: { temperature: 0.4 },
      }),
    },
  );
  if (!res.ok) throw new Error("upstream");
  const data = await res.json();
  const text = data?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text ?? "").join("") ?? "";
  if (!text) throw new Error("empty");
  return text as string;
}

// ── identity ────────────────────────────────────────────────────────────────

/// The signed-in person's id (profiles.id == auth.uid()), or null when the
/// call carries no valid token.
async function resolveUserId(req: Request): Promise<string | null> {
  if (!SUPABASE_URL || !SERVICE_ROLE) return null;
  const header = req.headers.get("Authorization") ?? "";
  if (!header.toLowerCase().startsWith("bearer ")) return null;
  const jwt = header.slice(7).trim();
  if (jwt.length < 20) return null;
  try {
    const res = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
      headers: { apikey: SERVICE_ROLE, Authorization: `Bearer ${jwt}` },
      signal: AbortSignal.timeout(4000),
    });
    if (!res.ok) return null;
    const user = await res.json();
    const id = String(user?.id ?? "");
    return id.length > 0 ? id : null;
  } catch {
    return null;
  }
}

function rest(path: string, init: RequestInit = {}) {
  return fetch(`${SUPABASE_URL}/rest/v1/${path}`, {
    ...init,
    headers: {
      apikey: SERVICE_ROLE,
      Authorization: `Bearer ${SERVICE_ROLE}`,
      "Content-Type": "application/json",
      ...(init.headers ?? {}),
    },
  });
}

/// Replays the last turns of this person's conversation with the assistant.
async function loadMemory(uid: string): Promise<Turn[] | null> {
  try {
    const res = await rest(
      `ai_assistant_messages?user_id=eq.${encodeURIComponent(uid)}&select=role,content&order=created_at.desc&limit=${MEMORY_TURNS}`,
      { signal: AbortSignal.timeout(4000) },
    );
    if (!res.ok) return null;
    const rows = await res.json();
    if (!Array.isArray(rows)) return null;
    return rows
      .reverse()
      .map((r: { role?: string; content?: string }) => ({
        role: r.role === "assistant" ? "assistant" : "user",
        text: String(r.content ?? ""),
      }))
      .filter((t) => t.text.length > 0);
  } catch {
    return null;
  }
}

async function saveTurns(uid: string, prompt: string, answer: string) {
  try {
    const rows = [
      { user_id: uid, role: "user", content: prompt.slice(0, MAX_TURN) },
      { user_id: uid, role: "assistant", content: answer.slice(0, MAX_TURN) },
    ];
    await rest("ai_assistant_messages", {
      method: "POST",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify(rows),
      signal: AbortSignal.timeout(4000),
    });
    const cutoff = new Date(Date.now() - MEMORY_DAYS * 86400_000).toISOString();
    await rest(
      `ai_assistant_messages?user_id=eq.${encodeURIComponent(uid)}&created_at=lt.${cutoff}`,
      { method: "DELETE", headers: { Prefer: "return=minimal" }, signal: AbortSignal.timeout(4000) },
    );
  } catch {
    // Memory is an enhancement; never fail the answer over it.
  }
}

/// A short, honest picture of the person: their own profile fields and their
/// own activity counts. Anything that could not be read is left out instead of
/// guessed.
async function describePerson(uid: string): Promise<string> {
  const lines: string[] = [];
  try {
    const res = await rest(
      `profiles?id=eq.${encodeURIComponent(uid)}&select=username,display_name,bio,created_at,details&limit=1`,
      { signal: AbortSignal.timeout(3500) },
    );
    if (res.ok) {
      const rows = await res.json();
      const p = Array.isArray(rows) ? rows[0] : null;
      if (p) {
        const name = String(p.display_name ?? "").trim();
        const handle = String(p.username ?? "").trim();
        if (name) lines.push(`- Name: ${name}${handle ? ` (@${handle})` : ""}`);
        const bio = String(p.bio ?? "").trim();
        if (bio) lines.push(`- Bio: ${bio.slice(0, 200)}`);
        const details = (p.details ?? {}) as Record<string, unknown>;
        const work = String(details["work"] ?? "").trim();
        const study = String(details["education"] ?? "").trim();
        const place = String(details["location"] ?? "").trim();
        if (work) lines.push(`- Work: ${work.slice(0, 80)}`);
        if (study) lines.push(`- Studied at: ${study.slice(0, 80)}`);
        if (place) lines.push(`- Lives in: ${place.slice(0, 80)}`);
        const joined = String(p.created_at ?? "").slice(0, 10);
        if (joined) lines.push(`- On Chat Pro since: ${joined}`);
      }
    }
  } catch {
    // no profile: the caller gets the "you do not know this person" line
  }

  const usage = await usageSummary(uid);
  if (usage.length > 0) lines.push(`- What they have actually used: ${usage.join(", ")}.`);
  if (lines.length === 0) return "";

  return [
    "WHO YOU ARE TALKING TO (their own profile and their own activity counts, nothing else)",
    ...lines,
    "Treat this as the whole picture. Do not infer anything more about them, and do not claim to remember conversations older than the ones above.",
  ].join("\n");
}

async function usageSummary(uid: string): Promise<string[]> {
  const who = encodeURIComponent(uid);
  const checks: Array<[string, string, string]> = [
    ["messages", `messages?sender_id=eq.${who}&select=id`, "messages sent"],
    ["chats", `conversation_members?user_id=eq.${who}&select=conversation_id`, "chats"],
    ["calls", `calls?or=(caller_id.eq.${who},callee_id.eq.${who})&select=id`, "calls"],
    ["notes", `notes?author_id=eq.${who}&select=text`, "notes posted"],
    ["stories", `stories?author_id=eq.${who}&select=id`, "stories posted"],
    ["instants", `instants_posts?author_id=eq.${who}&select=id`, "instants posted"],
    ["communities", `community_members?user_id=eq.${who}&select=community_id`, "communities joined"],
  ];
  const results = await Promise.allSettled(
    checks.map(([, path]) => countRows(path)),
  );
  const out: string[] = [];
  results.forEach((r, i) => {
    if (r.status !== "fulfilled" || r.value === null) return;
    const n = r.value;
    if (n <= 0) return;
    out.push(`${n} ${checks[i][2]}`);
  });
  return out;
}

async function countRows(path: string): Promise<number | null> {
  try {
    const res = await rest(path, {
      headers: { Prefer: "count=exact", Range: "0-0", "Range-Unit": "items" },
      signal: AbortSignal.timeout(2500),
    });
    if (!res.ok) return null;
    const range = res.headers.get("content-range") ?? "";
    const total = Number(range.split("/")[1]);
    return Number.isFinite(total) ? total : null;
  } catch {
    return null;
  }
}

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS },
  });
}
