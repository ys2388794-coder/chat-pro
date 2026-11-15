"use client";

import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { checkPin, clearPin, decryptText, hasPin, setPin } from "@/lib/crypto";
import { api, type ChatItem, type Me, type Person } from "@/lib/types";
import AuthForm from "./AuthForm";
import ChatWindow from "./ChatWindow";
import { usePrefs } from "./Prefs";

const AVATARS = ["🦊", "🐼", "🐯", "🦄", "🐙", "🦉", "🐸", "🐧", "🦁", "🐨", "🤖", "👾", "🧑‍🚀", "🧙", "🧛", "🥷"];

export default function ChatApp() {
  const { t, lang, setLang, theme, setTheme } = usePrefs();
  const [status, setStatus] = useState<"loading" | "anon" | "authed">("loading");
  const [me, setMe] = useState<Me | null>(null);
  const [chats, setChats] = useState<ChatItem[]>([]);
  const [active, setActive] = useState<Person | null>(null);
  const [q, setQ] = useState("");
  const [found, setFound] = useState<Person[]>([]);
  const [showSettings, setShowSettings] = useState(false);
  const [appLocked, setAppLocked] = useState<boolean | null>(null);
  const [lockedIds, setLockedIds] = useState<number[]>([]);
  const [unlocked, setUnlocked] = useState<number[]>([]);
  const [pinPrompt, setPinPrompt] = useState<null | { mode: "enter" | "set"; onOk: () => void }>(null);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setAppLocked(hasPin());
  }, []);

  const refresh = useCallback(async () => {
    try {
      const r = await api<{ me: Me; chats: ChatItem[] }>("/api/chats");
      setMe(r.me);
      setChats(r.chats);
      setStatus("authed");
    } catch {
      setStatus("anon");
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    refresh();
  }, [refresh]);

  useEffect(() => {
    if (status !== "authed") return;
    const id = setInterval(refresh, 4000);
    return () => clearInterval(id);
  }, [status, refresh]);

  // locked chats are stored locally per account
  useEffect(() => {
    if (!me) return;
    try {
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setLockedIds(JSON.parse(localStorage.getItem("chatpro:locked:" + me.username) ?? "[]"));
    } catch {
      setLockedIds([]);
    }
  }, [me?.username]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    const term = q.trim();
    if (!term) {
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setFound([]);
      return;
    }
    const id = setTimeout(async () => {
      try {
        const r = await api<{ users: Person[] }>(`/api/users?q=${encodeURIComponent(term)}`);
        setFound(r.users);
      } catch {
        setFound([]);
      }
    }, 250);
    return () => clearTimeout(id);
  }, [q]);

  function saveLocked(ids: number[]) {
    setLockedIds(ids);
    if (me) localStorage.setItem("chatpro:locked:" + me.username, JSON.stringify(ids));
  }

  function openChat(p: Person) {
    if (lockedIds.includes(p.id) && !unlocked.includes(p.id)) {
      setPinPrompt({
        mode: "enter",
        onOk: () => {
          setUnlocked((u) => [...u, p.id]);
          setActive(p);
        },
      });
      return;
    }
    setActive(p);
    setQ("");
  }

  function toggleLock(p: Person) {
    const doToggle = () => {
      if (lockedIds.includes(p.id)) saveLocked(lockedIds.filter((i) => i !== p.id));
      else {
        saveLocked([...lockedIds, p.id]);
        setUnlocked((u) => u.filter((i) => i !== p.id));
        setActive(null);
      }
    };
    if (!hasPin()) setPinPrompt({ mode: "set", onOk: doToggle });
    else doToggle();
  }

  async function logout() {
    await api("/api/auth/logout", { method: "POST" });
    setActive(null);
    setMe(null);
    setChats([]);
    setShowSettings(false);
    setStatus("anon");
  }

  if (status === "loading" || appLocked === null) return <Splash />;

  if (appLocked)
    return (
      <PinModal
        fullscreen
        mode="enter"
        onOk={() => setAppLocked(false)}
        onCancel={() => {}}
      />
    );

  if (status === "anon")
    return (
      <AuthForm
        onDone={() => {
          setStatus("loading");
          refresh();
        }}
      />
    );

  const needle = q.trim().toLowerCase().replace(/^@/, "");
  const visibleChats = needle
    ? chats.filter(
        (c) =>
          c.user.username.includes(needle) ||
          c.user.displayName.toLowerCase().includes(needle) ||
          (c.nickname ?? "").toLowerCase().includes(needle),
      )
    : chats;
  const pinnedChats = visibleChats.filter((c) => c.pinned);
  const otherChats = visibleChats.filter((c) => !c.pinned);
  const activeItem = active ? chats.find((c) => c.user.id === active.id) : undefined;
  const newUsers = found.filter((u) => !chats.some((c) => c.user.id === u.id));

  return (
    <div className="h-screen flex gap-3 p-2 md:p-4">
      {pinPrompt && (
        <PinModal
          mode={pinPrompt.mode}
          onOk={() => {
            pinPrompt.onOk();
            setPinPrompt(null);
          }}
          onCancel={() => setPinPrompt(null)}
        />
      )}
      {showSettings && me && (
        <Settings
          me={me}
          onClose={() => setShowSettings(false)}
          onSaved={refresh}
          onLogout={logout}
          onSetLang={setLang}
          onSetTheme={setTheme}
          lang={lang}
          theme={theme}
        />
      )}

      {/* sidebar */}
      <aside
        className={`glass rounded-[2rem] flex-col w-full md:w-96 md:flex shrink-0 min-h-0 ${active ? "hidden" : "flex"}`}
      >
        <div className="p-4 pb-2 flex items-center gap-2">
          <h1 className="text-2xl font-extrabold flex-1">💬 {t.chats}</h1>
          <button className="btn-ghost" onClick={() => setTheme(theme === "dark" ? "light" : "dark")}>
            {theme === "dark" ? "☀️" : "🌙"}
          </button>
          <button className="btn-ghost" onClick={() => setShowSettings(true)} aria-label={t.settings}>
            {me?.avatar ?? "⚙️"}
          </button>
        </div>
        <div className="px-4 pb-2">
          <input
            className="input"
            placeholder={t.searchPlaceholder}
            value={q}
            onChange={(e) => setQ(e.target.value)}
          />
        </div>

        <div className="flex-1 overflow-y-auto scroll-thin px-2 pb-3 space-y-1 min-h-0">
          {newUsers.length > 0 && (
            <>
              <SectionLabel>{t.newChat}</SectionLabel>
              {newUsers.map((u) => (
                <button
                  key={u.id}
                  onClick={() => openChat(u)}
                  className="w-full flex items-center gap-3 rounded-2xl p-3 hover:bg-white/20 text-start"
                >
                  <span className="text-3xl">{u.avatar}</span>
                  <span className="min-w-0">
                    <div className="font-semibold truncate">{u.displayName}</div>
                    <div className="text-xs" style={{ color: "var(--muted)" }}>
                      @{u.username}
                    </div>
                  </span>
                </button>
              ))}
            </>
          )}
          {pinnedChats.length > 0 && <SectionLabel>📌 {t.pinned}</SectionLabel>}
          {pinnedChats.map((c) => (
            <Row
              key={c.user.id}
              c={c}
              me={me!}
              selected={active?.id === c.user.id}
              locked={lockedIds.includes(c.user.id)}
              onOpen={() => openChat(c.user)}
            />
          ))}
          {pinnedChats.length > 0 && otherChats.length > 0 && <SectionLabel>{t.chats}</SectionLabel>}
          {otherChats.map((c) => (
            <Row
              key={c.user.id}
              c={c}
              me={me!}
              selected={active?.id === c.user.id}
              locked={lockedIds.includes(c.user.id)}
              onOpen={() => openChat(c.user)}
            />
          ))}
          {chats.length === 0 && newUsers.length === 0 && (
            <p className="text-center text-sm p-6" style={{ color: "var(--muted)" }}>
              {t.noChats}
            </p>
          )}
        </div>
      </aside>

      {/* conversation */}
      <section className={`glass rounded-[2rem] flex-1 min-w-0 overflow-hidden md:flex ${active ? "flex" : "hidden"}`}>
        {active && me ? (
          <div className="flex-1 min-w-0">
            <ChatWindow
              me={me}
              contact={activeItem?.user ?? active}
              pinned={activeItem?.pinned ?? false}
              streak={activeItem?.streak ?? 0}
              locked={lockedIds.includes(active.id)}
              onBack={() => setActive(null)}
              onChanged={refresh}
              onToggleLock={() => toggleLock(active)}
            />
          </div>
        ) : (
          <div className="flex-1 flex flex-col items-center justify-center gap-2 text-center p-8">
            <div className="text-6xl">🔐</div>
            <p className="font-semibold">{t.selectChat}</p>
            <p className="text-sm" style={{ color: "var(--muted)" }}>
              {t.e2ee}
            </p>
            <Link href="/" className="text-sm underline mt-4" style={{ color: "var(--muted)" }}>
              Chat Pro · architecture & roadmap
            </Link>
          </div>
        )}
      </section>
    </div>
  );
}

function Splash() {
  return (
    <div className="min-h-screen flex items-center justify-center text-5xl animate-pulse">💬</div>
  );
}

function SectionLabel({ children }: { children: React.ReactNode }) {
  return (
    <div className="px-3 pt-2 text-xs font-semibold uppercase tracking-wide" style={{ color: "var(--muted)" }}>
      {children}
    </div>
  );
}

function Row({
  c,
  me,
  selected,
  locked,
  onOpen,
}: {
  c: ChatItem;
  me: Me;
  selected: boolean;
  locked: boolean;
  onOpen: () => void;
}) {
  const { t } = usePrefs();
  const [preview, setPreview] = useState<string | null | undefined>(undefined);
  const last = c.last;

  useEffect(() => {
    if (!last || locked) return;
    let off = false;
    decryptText(me.username, c.user.publicKey, last.ciphertext, last.iv).then((p) => {
      if (!off) setPreview(p);
    });
    return () => {
      off = true;
    };
  }, [last, locked, me.username, c.user.publicKey]);

  const text = locked
    ? `🔒 ${t.locked}`
    : !last
      ? ""
      : preview === undefined
        ? "…"
        : preview === null
          ? t.cantDecrypt
          : (last.senderId === me.id ? "↩ " : "") + preview;

  return (
    <button
      onClick={onOpen}
      className={`w-full flex items-center gap-3 rounded-2xl p-3 text-start transition ${
        selected ? "bg-white/30" : "hover:bg-white/15"
      }`}
    >
      <span className="text-3xl">{c.user.avatar}</span>
      <span className="min-w-0 flex-1">
        <div className="flex items-center gap-1">
          <span className="font-semibold truncate">{c.nickname || c.user.displayName}</span>
          {c.streak > 0 && <span className="text-xs">🔥{c.streak}</span>}
          {c.pinned && <span className="text-xs">📌</span>}
          {c.blocked && <span className="text-xs">🚫</span>}
        </div>
        <div className="text-sm truncate" style={{ color: "var(--muted)" }}>
          {text}
        </div>
      </span>
      {last && (
        <span className="text-[10px]" style={{ color: "var(--muted)" }}>
          {new Date(last.createdAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}
        </span>
      )}
    </button>
  );
}

function PinModal({
  mode,
  onOk,
  onCancel,
  fullscreen,
}: {
  mode: "enter" | "set";
  onOk: () => void;
  onCancel: () => void;
  fullscreen?: boolean;
}) {
  const { t } = usePrefs();
  const [pin, setPinVal] = useState("");
  const [err, setErr] = useState("");

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (mode === "set") {
      if (!/^\d{4,8}$/.test(pin)) return setErr("4-8 digits");
      await setPin(pin);
      onOk();
    } else if (await checkPin(pin)) onOk();
    else {
      setErr(t.wrongPin);
      setPinVal("");
    }
  }

  return (
    <div
      className={`${fullscreen ? "min-h-screen" : "fixed inset-0 z-50 bg-black/30"} flex items-center justify-center p-4`}
    >
      <form onSubmit={submit} className="glass-strong pop rounded-[2rem] p-8 w-full max-w-xs space-y-4 text-center">
        <div className="text-5xl">🔒</div>
        <h2 className="font-bold text-lg">{mode === "set" ? t.setPin : t.enterPin}</h2>
        <input
          className="input text-center text-2xl tracking-[0.5em]"
          type="password"
          inputMode="numeric"
          autoFocus
          maxLength={8}
          value={pin}
          onChange={(e) => setPinVal(e.target.value.replace(/\D/g, ""))}
        />
        {err && <p className="text-sm text-red-500">{err}</p>}
        <button className="btn w-full">{mode === "set" ? t.save : t.unlockBtn}</button>
        {!fullscreen && (
          <button type="button" className="text-sm underline" onClick={onCancel}>
            {t.cancel}
          </button>
        )}
      </form>
    </div>
  );
}

function Settings({
  me,
  onClose,
  onSaved,
  onLogout,
  onSetLang,
  onSetTheme,
  lang,
  theme,
}: {
  me: Me;
  onClose: () => void;
  onSaved: () => void;
  onLogout: () => void;
  onSetLang: (l: "en" | "ar") => void;
  onSetTheme: (t: "light" | "dark") => void;
  lang: "en" | "ar";
  theme: "light" | "dark";
}) {
  const { t } = usePrefs();
  const [displayName, setDisplayName] = useState(me.displayName);
  const [bio, setBio] = useState(me.bio ?? "");
  const [mood, setMood] = useState(me.mood ?? "");
  const [avatar, setAvatar] = useState(me.avatar);
  const [pinSet, setPinSet] = useState(() => hasPin());
  const [settingPin, setSettingPin] = useState(false);

  async function save() {
    await api("/api/me", { method: "PATCH", body: JSON.stringify({ displayName, bio, mood, avatar }) });
    onSaved();
    onClose();
  }

  return (
    <div className="fixed inset-0 z-40 bg-black/30 flex items-center justify-center p-4" onClick={onClose}>
      {settingPin && (
        <PinModal
          mode="set"
          onOk={() => {
            setPinSet(true);
            setSettingPin(false);
          }}
          onCancel={() => setSettingPin(false)}
        />
      )}
      <div
        className="glass-strong pop rounded-[2rem] p-6 w-full max-w-md max-h-[90vh] overflow-y-auto scroll-thin space-y-4"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center">
          <h2 className="text-xl font-bold flex-1">
            {avatar} @{me.username}
          </h2>
          <button className="btn-ghost" onClick={onClose}>
            ✕
          </button>
        </div>

        <div>
          <label className="text-xs font-semibold">{t.avatar}</label>
          <div className="flex flex-wrap gap-1 mt-1">
            {AVATARS.map((a) => (
              <button
                key={a}
                onClick={() => setAvatar(a)}
                className={`text-2xl rounded-xl p-1.5 ${avatar === a ? "bg-white/40 ring-2 ring-[var(--accent)]" : "hover:bg-white/20"}`}
              >
                {a}
              </button>
            ))}
          </div>
        </div>
        <input className="input" placeholder={t.displayName} value={displayName} onChange={(e) => setDisplayName(e.target.value)} />
        <input className="input" placeholder={t.mood + " 😊"} value={mood} onChange={(e) => setMood(e.target.value)} maxLength={40} />
        <textarea className="input" rows={2} placeholder={t.bio} value={bio} onChange={(e) => setBio(e.target.value)} maxLength={160} />

        <div className="flex items-center gap-2 flex-wrap">
          <span className="text-sm font-semibold flex-1">{t.language}</span>
          <button className={lang === "en" ? "btn" : "btn-ghost"} onClick={() => onSetLang("en")}>
            English
          </button>
          <button className={lang === "ar" ? "btn" : "btn-ghost"} onClick={() => onSetLang("ar")}>
            العربية
          </button>
        </div>
        <div className="flex items-center gap-2">
          <span className="text-sm font-semibold flex-1">{t.theme}</span>
          <button className={theme === "light" ? "btn" : "btn-ghost"} onClick={() => onSetTheme("light")}>
            ☀️
          </button>
          <button className={theme === "dark" ? "btn" : "btn-ghost"} onClick={() => onSetTheme("dark")}>
            🌙
          </button>
        </div>
        <div className="flex items-center gap-2">
          <span className="text-sm font-semibold flex-1">🔒 {t.appLock}</span>
          {pinSet ? (
            <button
              className="btn-ghost"
              onClick={() => {
                clearPin();
                setPinSet(false);
              }}
            >
              {t.removePin}
            </button>
          ) : (
            <button className="btn-ghost" onClick={() => setSettingPin(true)}>
              {t.setPin}
            </button>
          )}
        </div>

        <div className="flex gap-2 pt-2">
          <button className="btn flex-1" onClick={save}>
            {t.save}
          </button>
          <button className="btn-ghost" onClick={onLogout}>
            {t.logout}
          </button>
        </div>
      </div>
    </div>
  );
}
