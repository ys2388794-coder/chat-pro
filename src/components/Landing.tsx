"use client";

import Link from "next/link";
import { usePrefs } from "./Prefs";

const roadmap = [
  {
    v: "V1.0",
    title: "Foundation & encrypted chat",
    status: "Live in web edition",
    items: ["Liquid Glass UI · dark/light", "E2EE 1-on-1 (ECDH + AES-GCM)", "App PIN + Locked chats", "Chat pins · pinned & starred messages", "Streaks 🔥 · nicknames · block/report", "AR/EN with RTL"],
  },
  {
    v: "V2.0",
    title: "Rich media & stories",
    status: "Planned",
    items: ["Voice & video notes", "View once / twice", "WebRTC P2P file transfer", "WhatsApp .txt importer", "24h Status + Notes", "Sticker maker · GIFs · avatars"],
  },
  {
    v: "V3.0",
    title: "Profiles & groups",
    status: "Planned",
    items: ["Social links hub", "Favorites showcase", "Mood · privacy controls", "Groups with admin roles", "Instants feed"],
  },
  {
    v: "V4.x",
    title: "Communities, AI & widgets",
    status: "Planned",
    items: ["5,000-member communities", "Multi-model free AI hub", "Scheduled messages", "Live location · screen share", "Home-screen widgets"],
  },
];

const stack = [
  ["Client", "Flutter (Android 32/64-bit, iOS, Windows) + Web", "Free / OSS"],
  ["Auth & relay", "Firebase Spark (Auth, Firestore) — no card", "$0"],
  ["Storage", "On-device SQLite · WebRTC P2P for files", "$0"],
  ["Build", "GitHub Actions → APK (universal + 32/64-bit)", "$0"],
  ["Distribution", "GitHub Releases + Vercel page (no $25 Play fee)", "$0"],
  ["AI", "Bring-your-own free keys: Gemini · Groq · OpenRouter · HF", "$0"],
];

export default function Landing() {
  const { t, lang, setLang, theme, setTheme } = usePrefs();
  return (
    <main className="max-w-5xl mx-auto px-4 py-8 space-y-10">
      <nav className="flex items-center gap-2">
        <span className="text-xl font-extrabold flex-1">💬 {t.appName}</span>
        <Link href="/architecture" className="btn-ghost text-sm">
          Architecture
        </Link>
        <button className="btn-ghost" onClick={() => setLang(lang === "en" ? "ar" : "en")}>
          {lang === "en" ? "العربية" : "English"}
        </button>
        <button className="btn-ghost" onClick={() => setTheme(theme === "dark" ? "light" : "dark")}>
          {theme === "dark" ? "☀️" : "🌙"}
        </button>
      </nav>

      <section className="glass rounded-[2.5rem] p-8 md:p-14 text-center space-y-5 pop">
        <div className="text-6xl">💬</div>
        <h1 className="text-4xl md:text-6xl font-extrabold">{t.appName}</h1>
        <p className="text-lg md:text-xl" style={{ color: "var(--muted)" }}>
          {t.tagline}
        </p>
        <p className="max-w-2xl mx-auto">
          A zero-budget messenger: messages live on your device, only encrypted blobs pass through a free relay, files travel
          peer-to-peer, and APKs are built for free by GitHub Actions.
        </p>
        <div className="flex gap-3 justify-center flex-wrap">
          <Link href="/chat" className="btn text-lg">
            Open web app
          </Link>
          <a href="https://github.com/your-user/chat-pro/releases/latest" className="btn-ghost text-lg">
            ⬇ Download APK
          </a>
        </div>
        <p className="text-xs" style={{ color: "var(--muted)" }}>
          Set the Download link to your GitHub Releases URL once the repo is pushed.
        </p>
      </section>

      <section className="grid gap-4 md:grid-cols-2">
        {roadmap.map((r) => (
          <div key={r.v} className="glass rounded-3xl p-6 space-y-2">
            <div className="flex items-center gap-2">
              <span className="btn" style={{ padding: "0.15rem 0.8rem" }}>
                {r.v}
              </span>
              <h2 className="font-bold flex-1">{r.title}</h2>
              <span className="text-xs" style={{ color: "var(--muted)" }}>
                {r.status}
              </span>
            </div>
            <ul className="text-sm space-y-1 list-disc ps-5">
              {r.items.map((i) => (
                <li key={i}>{i}</li>
              ))}
            </ul>
          </div>
        ))}
      </section>

      <section className="glass rounded-3xl p-6 overflow-x-auto">
        <h2 className="font-bold text-xl mb-3">Zero-cost stack</h2>
        <table className="w-full text-sm text-start">
          <tbody>
            {stack.map(([a, b, c]) => (
              <tr key={a} className="border-t" style={{ borderColor: "var(--glass-border)" }}>
                <td className="py-2 pe-4 font-semibold whitespace-nowrap">{a}</td>
                <td className="py-2 pe-4">{b}</td>
                <td className="py-2 font-bold text-emerald-500">{c}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </section>
    </main>
  );
}
