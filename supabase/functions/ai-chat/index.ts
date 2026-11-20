// Chat Pro — AI assistant proxy (free-tier friendly).
// Provider priority: Groq (GROQ_API_KEY) -> OpenRouter (OPENROUTER_API_KEY)
// -> Gemini (GEMINI_API_KEY). All keys are server-side Supabase secrets:
//   supabase secrets set GROQ_API_KEY=... OPENROUTER_API_KEY=... GEMINI_API_KEY=...
// Deploy: supabase functions deploy ai-chat
// POST { prompt: string, history?: {role, text}[] } -> { text, provider }

type Turn = { role: string; text: string };

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: { prompt?: string; history?: Turn[] };
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const prompt = (body.prompt ?? "").trim();
  if (!prompt) return json({ error: "empty_prompt" }, 400);

  const history = (body.history ?? []).slice(-10);
  const messages = [
    { role: "system", content: "You are Chat Pro's friendly assistant. Reply helpfully and concisely in the user's language." },
    ...history.map((t) => ({
      role: t.role === "model" || t.role === "assistant" ? "assistant" : "user",
      content: t.text,
    })),
    { role: "user", content: prompt },
  ];

  const groqKey = Deno.env.get("GROQ_API_KEY");
  const openRouterKey = Deno.env.get("OPENROUTER_API_KEY");
  const geminiKey = Deno.env.get("GEMINI_API_KEY");

  try {
    if (groqKey) {
      const text = await openAiCompatible(
        "https://api.groq.com/openai/v1/chat/completions",
        groqKey,
        Deno.env.get("GROQ_MODEL") ?? "llama-3.3-70b-versatile",
        messages,
      );
      return json({ text, provider: "groq" });
    }
    if (openRouterKey) {
      const text = await openAiCompatible(
        "https://openrouter.ai/api/v1/chat/completions",
        openRouterKey,
        Deno.env.get("OPENROUTER_MODEL") ?? "meta-llama/llama-3.3-70b-instruct:free",
        messages,
      );
      return json({ text, provider: "openrouter" });
    }
    if (geminiKey) {
      const model = Deno.env.get("GEMINI_MODEL") ?? "gemini-2.0-flash";
      const contents = [
        ...history.map((t) => ({
          role: t.role === "model" || t.role === "assistant" ? "model" : "user",
          parts: [{ text: t.text }],
        })),
        { role: "user", parts: [{ text: prompt }] },
      ];
      const res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${geminiKey}`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ contents }),
        },
      );
      if (!res.ok) return json({ error: "assistant_unavailable" }, 502);
      const data = await res.json();
      const text = data?.candidates?.[0]?.content?.parts?.map((p: { text?: string }) => p.text ?? "").join("") ?? "";
      if (!text) return json({ error: "assistant_unavailable" }, 502);
      return json({ text, provider: "gemini" });
    }
  } catch {
    return json({ error: "assistant_unavailable" }, 502);
  }
  return json({ error: "assistant_not_configured" }, 503);
});

async function openAiCompatible(url: string, key: string, model: string, messages: unknown) {
  const res = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${key}` },
    body: JSON.stringify({ model, messages, temperature: 0.7 }),
  });
  if (!res.ok) throw new Error("upstream");
  const data = await res.json();
  const text = data?.choices?.[0]?.message?.content ?? "";
  if (!text) throw new Error("empty");
  return text as string;
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
