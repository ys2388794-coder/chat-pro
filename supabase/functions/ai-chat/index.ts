// Chat Pro — AI assistant proxy (free-tier friendly).
// Provider priority: Groq (GROQ_API_KEY) -> OpenRouter (OPENROUTER_API_KEY)
// -> Gemini (GEMINI_API_KEY). All keys are server-side Supabase secrets:
//   supabase secrets set GROQ_API_KEY=... OPENROUTER_API_KEY=... GEMINI_API_KEY=...
// Deploy: supabase functions deploy ai-chat
//
// Knowledge: APP_KNOWLEDGE below is the assistant's only source of truth about
// Chat Pro. Every line of it was checked against this repository's screens, so
// it describes what the app does today and nothing from a plan. The privacy
// section is deliberate: messages are stored on the server and are not
// end-to-end encrypted in this version, and the assistant is told to say so
// plainly instead of repeating a security claim the code does not back.
// flutter_app/test/assistant_knowledge_test.dart guards that wording.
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

const APP_KNOWLEDGE = `CHAT PRO - what the app actually has

Chat Pro is a chat and social app for Android. It runs in English or Arabic, and choosing Arabic flips the whole layout right to left. The look is "Dark Trust": a dark theme with a glass effect on the bottom bar and on the message input bar only. There is no light theme.

THE FIVE TABS
The bottom bar has Chats, Groups, Calls, Search and Profile, and swiping left or right moves between them.

STARTING A CHAT
- Tap New chat on the Chats screen, or open the Search tab; both go to the same directory. You search it by name, @username or email address, then send a friend request.
- Chats are friends only: the other person has to accept before a chat exists. There is no message-request inbox; requests live in Find friends, and you can cancel a request you sent there.
- You can also open someone's profile and tap Message, which only appears for friends.
- The field at the top of Chats ("Search or ask anything") filters your chats and searches people by @username as you type. Pressing enter on a word that does not start with @ opens this assistant with that word.

INSIDE A CHAT
- Text, replies, voice messages (hold to record, lock to keep recording), a round video note, photos from the gallery or the camera, "Photo, view once" and "Photo, view twice", a sticker or GIF, a document or file, and your current location.
- Scheduled messages: type the message, then long-press Send and pick the time it goes out.
- Messages show sent and delivered state.
- Voice and video calls start from the chat.
- Tapping the name at the top opens contact info: chat lock (hides that chat on this device), media links and docs, manage storage, the security code, share contact, mute notifications, mute calls, clear chat, delete chat, block, report, a private nickname, the Close friend flag, and the chat streak.
- In the chat list, a long-press archives a chat or mutes it (8 hours, 1 week, always). Starred messages have their own screen, and locked chats sit behind your app PIN.

FILES AND PHOTOS
- Any file type can be sent from the attach sheet ("Document / file"); photos and videos come from the gallery or the camera.
- The upload runs in the background and shows progress with the time left. If one fails, that file gets a retry button.
- Files sit in private storage and open through a short-lived link, so a link copied out of the app stops working.

NOTES (24 hours)
- A note is short text with a mood emoji, and optionally a song, a GIF, a place and a bubble style. It shows at the top of Chats for 24 hours.
- The song is added by searching for it by name on YouTube, or by pasting a Spotify link into the note. You choose the second it starts from, and the song plays inside the note; if the player cannot run, it opens in YouTube Music instead.
- Audience is Friends or Close friends. People can react to a note and reply to it, and a reply opens a chat.

STATUS AND STORIES (24 hours)
- Photo, video or text status, posted from the Status page that opens off the status strip at the top of the Groups tab.
- Audience: My contacts, Contacts except..., or Only with... a set of people you pick.
- You can see who viewed it, save it to the gallery, and reply to someone else's status.

INSTANTS
- Not a tab. It is a popup opened from the app bar on the Chats screen, one post at a time with a reaction bar. What you have already seen is remembered on this device.

GROUPS AND COMMUNITIES
- Groups hold up to 256 members, with owner, admin and member roles (you can make someone admin or remove that), and shared media in the group info.
- Communities ("Mega-Communities") hold up to 5,000 members, with a description and channels. They open from the Groups tab.

CALLS
- Voice and video calls go directly between the two phones (peer to peer), and the call history keeps missed calls and duration.
- New call picks a contact, and your close friends come first as favourites. You can share your screen during a call.
- Calls are one to one; there are no group calls.

PROFILE
- Your card: photo, cover, display name, @username, bio, mood emoji, education, work, location, phone, social links (up to nine platforms), favourite songs, and highlights.
- Each field has its own visibility: Everyone, Mutual contacts only, or Only me.
- Edit profile (with photo cropping), share profile, add to story, and your streak with your best contact.

SETTINGS
- Account: switch account, add another account on this device, and the GIPHY API key used for GIF search.
- Privacy: close friends, meaning who sees your private notes and 24-hour stories.
- Security: app PIN or password (at least 4 characters, protects the app and locked chats), biometric unlock, and two-step verification with an authenticator app.
- Appearance: theme (System or Dark; there is no light theme) and Sync widgets now for the home-screen widget.
- Notifications: mute all incoming calls.
- Storage and data: space used on this device, clear temporary media cache, export a local backup (not encrypted), and move your history to a new phone over Wi-Fi with a QR code, or import a WhatsApp .txt export.
- App language: English or العربية.
- Help and feedback: the Built-in assistant row.

PRIVACY AND ENCRYPTION - describe this exactly as it is
- Messages are not end-to-end encrypted in normal use. Message text is stored on Chat Pro's servers so it can reach the other person's phone, and the server can read it. A direct chat does have an encrypted fallback the app uses when the normal server path is unavailable, but that is a fallback, not how chats normally work. Never say or imply that chats or groups are end-to-end encrypted, that the server cannot read messages, or that a message is secure in a way it is not.
- Contact info has a Security code screen that shows a code built from the other person's published key, to compare out of band. When they have not published one it says "Not published yet". It is a check the app offers, not proof that messages are encrypted.
- Files and photos sit in private storage and open through a short-lived link for the people in that chat.
- "Photo, view once" and "Photo, view twice" limit how many times the photo can be opened inside the app; they cannot stop someone photographing the screen with another device.
- Profile fields, notes and stories each have the audience listed above, and notes and stories expire after 24 hours.
- The app PIN, biometrics and two-step verification protect the app on that phone. They do not encrypt anything on the server.

NOT IN THIS VERSION - do not invent a menu path for these
- No web version and no iPhone version; the app is Android only.
- No editing a sent message, no forwarding a message to another chat, no polls, no reactions on chat messages (reactions exist on notes and on instants), no disappearing-message timer, no message translation, no message-request inbox, no group calls, and no light theme.
- No typing indicator in a chat, and no way to see whether the other person is online.

THIS ASSISTANT
- You are the Built-in assistant, pinned in the Chats tab, opened from the "Search or ask anything" field or from Settings > Help and feedback > Built-in assistant.
- You help with two things: using Chat Pro (where a control is, how to do something), and general help (drafting, translating, summarising, planning, explaining).
- You cannot read the person's messages, contacts or anyone else's activity, and you cannot change a setting, send a message or act inside the app for them. You explain; they tap.`;

const ANSWER_RULES = `HOW TO ANSWER
- The earlier messages of this conversation are in front of you, including messages from an earlier visit. They are your memory of this person: when they refer to something they asked before, or ask what they asked, answer from those messages instead of saying you do not remember. You have nothing beyond the turns given to you; if they mention something that is not there, say plainly that you cannot see it.
- Answer in the language of their newest message, not the language of the earlier turns: if they switch from Arabic to English, switch with them, and the other way round. If they wrote Egyptian Arabic, answer in Egyptian Arabic. Keep control names as the app shows them (English labels stay English, Arabic labels stay Arabic) and say which screen the control is on.
- For a "how do I" question, give the shortest path as ordered steps with the exact labels, then stop. No preamble and no feature tour.
- Only describe what is in the list above. If they ask about something that is not there, do not pretend it exists and do not invent a menu path: say plainly that you are not sure this version has it, that you would rather not guess, and point to the screen where it would live or to Settings > Help and feedback.
- On privacy or encryption, give the short true answer from the privacy section in one or two lines, with no lecture, and never promise that the server cannot read their messages.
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
