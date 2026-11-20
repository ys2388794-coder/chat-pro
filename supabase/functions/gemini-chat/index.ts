// Chat Pro — Gemini proxy Edge Function.
// The GEMINI_API_KEY is a server-side secret (Supabase → Edge Functions →
// Secrets). It is NEVER shipped inside the APK. The Flutter app invokes
// this function via supabase.functions.invoke('gemini-chat', ...).
//
// Deploy:  supabase functions deploy gemini-chat
// Secret:  supabase secrets set GEMINI_API_KEY=...

const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-2.0-flash";

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }
  const apiKey = Deno.env.get("GEMINI_API_KEY");
  if (!apiKey) {
    return json({ error: "assistant_not_configured" }, 503);
  }

  let prompt = "";
  let history: Array<{ role: string; text: string }> = [];
  try {
    const body = await req.json();
    prompt = String(body.prompt ?? "").slice(0, 4000);
    if (Array.isArray(body.history)) {
      history = body.history.slice(-10).map((h: Record<string, unknown>) => ({
        role: h.role === "assistant" ? "model" : "user",
        text: String(h.text ?? "").slice(0, 2000),
      }));
    }
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  if (!prompt) return json({ error: "empty_prompt" }, 400);

  const contents = [
    ...history.map((h) => ({ role: h.role, parts: [{ text: h.text }] })),
    { role: "user", parts: [{ text: prompt }] },
  ];

  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${apiKey}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ contents }),
    },
  );
  if (!res.ok) {
    return json({ error: "assistant_unavailable" }, 502);
  }
  const data = await res.json();
  const text =
    data?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text ?? "").join("") ?? "";
  return json({ text });
});

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
