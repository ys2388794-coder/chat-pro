"use client";

import { useState } from "react";
import { ensureKeyPair, cryptoAvailable } from "@/lib/crypto";
import { api } from "@/lib/types";
import { usePrefs } from "./Prefs";

export default function AuthForm({ onDone }: { onDone: () => void }) {
  const { t, lang, setLang, theme, setTheme } = usePrefs();
  const [mode, setMode] = useState<"login" | "register">("login");
  const [username, setUsername] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    if (!cryptoAvailable()) return setError(t.insecure);
    setBusy(true);
    try {
      const uname = username.trim().toLowerCase().replace(/^@/, "");
      const publicKey = await ensureKeyPair(uname);
      await api(`/api/auth/${mode}`, {
        method: "POST",
        body: JSON.stringify({ username: uname, displayName, password, publicKey }),
      });
      onDone();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Error");
    } finally {
      setBusy(false);
    }
  }

  return (
    <main className="min-h-screen flex items-center justify-center p-4">
      <div className="absolute top-4 end-4 flex gap-2">
        <button className="btn-ghost" onClick={() => setLang(lang === "en" ? "ar" : "en")}>
          {lang === "en" ? "العربية" : "English"}
        </button>
        <button className="btn-ghost" onClick={() => setTheme(theme === "dark" ? "light" : "dark")}>
          {theme === "dark" ? "☀️" : "🌙"}
        </button>
      </div>
      <form onSubmit={submit} className="glass pop w-full max-w-sm rounded-[2rem] p-8 space-y-4">
        <div className="text-center space-y-1">
          <div className="text-5xl">💬</div>
          <h1 className="text-3xl font-extrabold">{t.appName}</h1>
          <p className="text-sm" style={{ color: "var(--muted)" }}>
            {t.tagline}
          </p>
        </div>
        <input
          className="input"
          placeholder={"@" + t.username}
          value={username}
          onChange={(e) => setUsername(e.target.value)}
          autoCapitalize="none"
          autoComplete="username"
          required
        />
        {mode === "register" && (
          <input
            className="input"
            placeholder={t.displayName}
            value={displayName}
            onChange={(e) => setDisplayName(e.target.value)}
          />
        )}
        <input
          className="input"
          type="password"
          placeholder={t.password}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          autoComplete={mode === "login" ? "current-password" : "new-password"}
          required
          minLength={8}
        />
        {error && <p className="text-sm text-red-500">{error}</p>}
        <button className="btn w-full" disabled={busy}>
          {busy ? "…" : mode === "login" ? t.login : t.register}
        </button>
        <button
          type="button"
          className="w-full text-sm underline"
          style={{ color: "var(--muted)" }}
          onClick={() => setMode(mode === "login" ? "register" : "login")}
        >
          {mode === "login" ? t.noAccount : t.haveAccount}
        </button>
        <p className="text-center text-xs" style={{ color: "var(--muted)" }}>
          🔐 {t.e2ee}
        </p>
      </form>
    </main>
  );
}
