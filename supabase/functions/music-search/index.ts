// Chat Pro — YouTube music search Edge Function.
//
// YOUTUBE_API_KEY is a server-side secret (Supabase → Edge Functions →
// Secrets). It never ships inside the APK: the app calls this function and this
// function calls YouTube. The key is not echoed in any response.
//
// Deploy:  supabase functions deploy music-search
// Secret:  supabase secrets set YOUTUBE_API_KEY=...
//
// Quota: search.list costs 100 units of the 10,000/day default and
// videos.list costs 1, so a search is the expensive call. The app searches
// only when the person asks (typing pauses, then Enter), never per keystroke.
//
// POST { query?: string, region?: string }
//   query present -> search.list for that text, music category only
//   query absent  -> videos.list chart=mostPopular in the music category
// 200 { query, songs: [{ videoId, title, channel, durationS, thumbnail }] }
// 503 { error: "music_not_configured" }  no key on the server
// 502 { error: "music_unavailable" }     YouTube refused or failed

const YOUTUBE = "https://www.googleapis.com/youtube/v3";
const MUSIC_CATEGORY = "10";
const MAX_RESULTS = 20;

const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};

type Song = {
  videoId: string;
  title: string;
  channel: string;
  durationS: number | null;
  thumbnail: string;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const apiKey = Deno.env.get("YOUTUBE_API_KEY");
  if (!apiKey) return json({ error: "music_not_configured" }, 503);

  let query = "";
  let region = "EG";
  try {
    const body = await req.json();
    query = String(body?.query ?? "").trim().slice(0, 120);
    const asked = String(body?.region ?? "").trim().toUpperCase();
    if (/^[A-Z]{2}$/.test(asked)) region = asked;
  } catch {
    return json({ error: "bad_request" }, 400);
  }

  try {
    const songs = query ? await search(apiKey, query) : await trending(apiKey, region);
    return json({ query, songs });
  } catch (e) {
    console.error("music-search failed", e instanceof Error ? e.message : e);
    return json({ error: "music_unavailable" }, 502);
  }
});

async function search(apiKey: string, query: string): Promise<Song[]> {
  const url = new URL(`${YOUTUBE}/search`);
  url.search = new URLSearchParams({
    key: apiKey,
    part: "snippet",
    type: "video",
    videoCategoryId: MUSIC_CATEGORY,
    maxResults: String(MAX_RESULTS),
    q: query,
  }).toString();
  const res = await fetch(url);
  if (!res.ok) throw new Error(`search ${res.status}`);
  const data = await res.json();
  const items: Record<string, any>[] = data?.items ?? [];
  const ids = items.map((i) => String(i?.id?.videoId ?? "")).filter(Boolean);
  const details = await detailsById(apiKey, ids);
  return items.map((item) => {
    const videoId = String(item?.id?.videoId ?? "");
    const snippet = item?.snippet ?? {};
    const full = details.get(videoId);
    return {
      videoId,
      title: clean(full?.title ?? snippet?.title ?? ""),
      channel: clean(full?.channel ?? snippet?.channelTitle ?? ""),
      durationS: full?.durationS ?? null,
      thumbnail: bestThumb(snippet?.thumbnails) || full?.thumbnail || "",
    };
  }).filter((s) => s.videoId && s.title);
}

async function trending(apiKey: string, region: string): Promise<Song[]> {
  const url = new URL(`${YOUTUBE}/videos`);
  url.search = new URLSearchParams({
    key: apiKey,
    part: "snippet,contentDetails",
    chart: "mostPopular",
    videoCategoryId: MUSIC_CATEGORY,
    regionCode: region,
    maxResults: String(MAX_RESULTS),
  }).toString();
  const res = await fetch(url);
  if (!res.ok) throw new Error(`videos ${res.status}`);
  const data = await res.json();
  const items: Record<string, any>[] = data?.items ?? [];
  return items.map((item) => ({
    videoId: String(item?.id ?? ""),
    title: clean(item?.snippet?.title ?? ""),
    channel: clean(item?.snippet?.channelTitle ?? ""),
    durationS: parseDuration(item?.contentDetails?.duration),
    thumbnail: bestThumb(item?.snippet?.thumbnails),
  })).filter((s) => s.videoId && s.title);
}

/// Lengths and canonical titles for the ids a search returned, in one call.
async function detailsById(apiKey: string, ids: string[]) {
  const out = new Map<string, { title: string; channel: string; durationS: number | null; thumbnail: string }>();
  if (ids.length === 0) return out;
  const url = new URL(`${YOUTUBE}/videos`);
  url.search = new URLSearchParams({
    key: apiKey,
    part: "snippet,contentDetails",
    id: ids.join(","),
    maxResults: String(ids.length),
  }).toString();
  const res = await fetch(url);
  if (!res.ok) return out;
  const data = await res.json();
  for (const item of (data?.items ?? []) as Record<string, any>[]) {
    const id = String(item?.id ?? "");
    if (!id) continue;
    out.set(id, {
      title: clean(item?.snippet?.title ?? ""),
      channel: clean(item?.snippet?.channelTitle ?? ""),
      durationS: parseDuration(item?.contentDetails?.duration),
      thumbnail: bestThumb(item?.snippet?.thumbnails),
    });
  }
  return out;
}

function bestThumb(thumbs: Record<string, any> | undefined): string {
  if (!thumbs) return "";
  for (const key of ["high", "medium", "standard", "default"]) {
    const url = thumbs?.[key]?.url;
    if (typeof url === "string" && url) return url;
  }
  return "";
}

/// PT1H2M3S -> 3723. Null when the length is absent or unreadable.
function parseDuration(iso: unknown): number | null {
  if (typeof iso !== "string") return null;
  const m = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/.exec(iso.trim());
  if (!m) return null;
  const [h, min, s] = [m[1], m[2], m[3]].map((v) => (v ? parseInt(v, 10) : 0));
  const total = h * 3600 + min * 60 + s;
  return total > 0 ? total : null;
}

/// YouTube returns titles HTML-escaped ("Don&#39;t"). The app shows plain text.
function clean(value: unknown): string {
  return String(value ?? "")
    .replaceAll("&amp;", "&")
    .replaceAll("&quot;", '"')
    .replaceAll("&#39;", "'")
    .replaceAll("&lt;", "<")
    .replaceAll("&gt;", ">")
    .trim();
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "content-type": "application/json" },
  });
}
