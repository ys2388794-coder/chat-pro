"use client";

import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { decryptText, encryptText } from "@/lib/crypto";
import { api, type Me, type Msg, type Person } from "@/lib/types";
import { usePrefs } from "./Prefs";

type Resp = { partner: Person; nickname: string | null; blocked: boolean; messages: Msg[] };

export default function ChatWindow({
  me,
  contact,
  pinned,
  locked,
  streak,
  onBack,
  onChanged,
  onToggleLock,
}: {
  me: Me;
  contact: Person;
  pinned: boolean;
  locked: boolean;
  streak: number;
  onBack: () => void;
  onChanged: () => void;
  onToggleLock: () => void;
}) {
  const { t } = usePrefs();
  const [data, setData] = useState<Resp | null>(null);
  const [plain, setPlain] = useState<Record<number, string | null>>({});
  const [text, setText] = useState("");
  const [tab, setTab] = useState<"all" | "starred" | "pinned">("all");
  const [q, setQ] = useState("");
  const [showSearch, setShowSearch] = useState(false);
  const [menu, setMenu] = useState(false);
  const [selected, setSelected] = useState<number | null>(null);
  const [err, setErr] = useState("");
  const endRef = useRef<HTMLDivElement>(null);
  const lastCount = useRef(0);

  const load = useCallback(async () => {
    try {
      setData(await api<Resp>(`/api/messages?with=${contact.id}`));
    } catch {
      /* ignore transient errors */
    }
  }, [contact.id]);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setData(null);
    setPlain({});
    lastCount.current = 0;
    load();
    const id = setInterval(load, 3000);
    return () => clearInterval(id);
  }, [load]);

  const partner = data?.partner ?? contact;
  const partnerKey = partner.publicKey;

  useEffect(() => {
    if (!data) return;
    const todo = data.messages.filter((m) => !(m.id in plain));
    if (!todo.length) return;
    let cancelled = false;
    (async () => {
      const out: Record<number, string | null> = {};
      for (const m of todo) out[m.id] = await decryptText(me.username, partnerKey, m.ciphertext, m.iv);
      if (!cancelled) setPlain((p) => ({ ...p, ...out }));
    })();
    return () => {
      cancelled = true;
    };
  }, [data, plain, me.username, partnerKey]);

  useEffect(() => {
    const n = data?.messages.length ?? 0;
    if (n !== lastCount.current) {
      lastCount.current = n;
      endRef.current?.scrollIntoView({ behavior: "smooth" });
    }
  }, [data]);

  const shown = useMemo(() => {
    let list = data?.messages ?? [];
    if (tab === "starred") list = list.filter((m) => m.starred);
    if (tab === "pinned") list = list.filter((m) => m.pinned);
    if (q.trim()) {
      const needle = q.trim().toLowerCase();
      list = list.filter((m) => (plain[m.id] ?? "").toLowerCase().includes(needle));
    }
    return list;
  }, [data, tab, q, plain]);

  const pinnedMsg = useMemo(() => [...(data?.messages ?? [])].reverse().find((m) => m.pinned), [data]);

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const body = text.trim();
    if (!body) return;
    setErr("");
    setText("");
    try {
      const enc = await encryptText(me.username, partnerKey, body);
      await api("/api/messages", { method: "POST", body: JSON.stringify({ to: contact.id, ...enc }) });
      await load();
      onChanged();
    } catch (e2) {
      setText(body);
      setErr(e2 instanceof Error ? e2.message : "Error");
    }
  }

  async function patch(id: number, body: object) {
    await api(`/api/messages/${id}`, { method: "PATCH", body: JSON.stringify(body) });
    await load();
  }

  async function contactAction(action: string, extra: object = {}) {
    setMenu(false);
    await api("/api/contacts", { method: "POST", body: JSON.stringify({ action, contactId: contact.id, ...extra }) });
    await load();
    onChanged();
  }

  const title = data?.nickname || partner.displayName;
  const blocked = data?.blocked ?? false;

  return (
    <div className="flex flex-col h-full min-h-0">
      {/* header */}
      <header className="glass-strong flex items-center gap-3 px-4 py-3 relative">
        <button className="btn-ghost md:hidden" onClick={onBack} aria-label={t.back}>
          ←
        </button>
        <div className="text-3xl">{partner.avatar}</div>
        <div className="min-w-0 flex-1">
          <div className="font-bold truncate">
            {title} {streak > 0 && <span title={t.streak}>🔥{streak}</span>}
          </div>
          <div className="text-xs truncate" style={{ color: "var(--muted)" }}>
            @{partner.username}
            {partner.mood ? ` · ${partner.mood}` : ""}
          </div>
        </div>
        <button className="btn-ghost" onClick={() => setShowSearch((s) => !s)} aria-label={t.searchInChat}>
          🔍
        </button>
        <button className="btn-ghost" onClick={() => setMenu((m) => !m)} aria-label="menu">
          ⋯
        </button>
        {menu && (
          <div className="glass-strong pop absolute end-3 top-14 z-20 rounded-2xl p-2 w-56 text-sm space-y-1">
            <MenuItem onClick={() => contactAction(pinned ? "unpin" : "pin")}>📌 {pinned ? t.unpin : t.pin}</MenuItem>
            <MenuItem
              onClick={() => {
                setMenu(false);
                const n = window.prompt(t.nicknamePrompt, data?.nickname ?? "");
                if (n !== null) contactAction("nickname", { nickname: n });
              }}
            >
              ✏️ {t.nickname}
            </MenuItem>
            <MenuItem
              onClick={() => {
                setMenu(false);
                onToggleLock();
              }}
            >
              🔒 {locked ? t.unlock : t.lock}
            </MenuItem>
            <MenuItem onClick={() => contactAction(blocked ? "unblock" : "block")}>
              🚫 {blocked ? t.unblock : t.block}
            </MenuItem>
            <MenuItem
              onClick={() => {
                setMenu(false);
                const r = window.prompt(t.reportReason);
                if (r) contactAction("report", { reason: r });
              }}
            >
              ⚠️ {t.report}
            </MenuItem>
          </div>
        )}
      </header>

      {/* tabs + search */}
      <div className="px-4 py-2 flex items-center gap-2 text-sm flex-wrap">
        {(["all", "starred", "pinned"] as const).map((k) => (
          <button
            key={k}
            onClick={() => setTab(k)}
            className={tab === k ? "btn" : "btn-ghost"}
            style={{ padding: "0.3rem 0.8rem" }}
          >
            {k === "all" ? t.all : k === "starred" ? `⭐ ${t.starred}` : `📌 ${t.pinnedMsgs}`}
          </button>
        ))}
        {showSearch && (
          <input
            autoFocus
            className="input flex-1 min-w-40"
            style={{ padding: "0.35rem 0.8rem" }}
            placeholder={t.searchInChat}
            value={q}
            onChange={(e) => setQ(e.target.value)}
          />
        )}
      </div>

      {pinnedMsg && tab === "all" && !q && (
        <div className="mx-4 mb-1 glass rounded-xl px-3 py-1.5 text-xs truncate">
          📌 {plain[pinnedMsg.id] ?? "…"}
        </div>
      )}

      {/* messages */}
      <div className="flex-1 min-h-0 overflow-y-auto scroll-thin px-4 py-2 space-y-2">
        <p className="text-center text-xs" style={{ color: "var(--muted)" }}>
          🔐 {t.e2ee}
        </p>
        {shown.map((m) => {
          const mine = m.senderId === me.id;
          const body = plain[m.id];
          return (
            <div key={m.id} className={`flex ${mine ? "justify-end" : "justify-start"} pop`}>
              <div className="max-w-[80%]">
                <button
                  onClick={() => setSelected(selected === m.id ? null : m.id)}
                  className={`${mine ? "bubble-me" : "bubble-them"} rounded-3xl px-4 py-2 text-start break-words whitespace-pre-wrap`}
                >
                  {body === undefined ? "…" : body === null ? <i className="opacity-70">{t.cantDecrypt}</i> : body}
                  <div className="text-[10px] opacity-70 mt-0.5 text-end">
                    {m.pinned && "📌 "}
                    {m.starred && "⭐ "}
                    {new Date(m.createdAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}
                  </div>
                </button>
                {selected === m.id && (
                  <div className={`flex gap-1 mt-1 text-xs flex-wrap ${mine ? "justify-end" : ""}`}>
                    <button className="btn-ghost" onClick={() => patch(m.id, { starred: !m.starred })}>
                      ⭐ {m.starred ? t.unstar : t.star}
                    </button>
                    <button className="btn-ghost" onClick={() => patch(m.id, { pinned: !m.pinned })}>
                      📌 {m.pinned ? t.unpinMsg : t.pinMsg}
                    </button>
                    {body && (
                      <button className="btn-ghost" onClick={() => navigator.clipboard?.writeText(body)}>
                        📋 {t.copy}
                      </button>
                    )}
                    {mine && (
                      <button
                        className="btn-ghost"
                        onClick={async () => {
                          await api(`/api/messages/${m.id}`, { method: "DELETE" });
                          setSelected(null);
                          load();
                          onChanged();
                        }}
                      >
                        🗑 {t.delete}
                      </button>
                    )}
                  </div>
                )}
              </div>
            </div>
          );
        })}
        <div ref={endRef} />
      </div>

      {/* composer */}
      {blocked ? (
        <div className="glass-strong text-center text-sm p-4">{t.blockedNote}</div>
      ) : (
        <form onSubmit={send} className="glass-strong p-3 flex gap-2 items-center">
          <input
            className="input"
            placeholder={t.typeMessage}
            value={text}
            onChange={(e) => setText(e.target.value)}
            maxLength={4000}
          />
          <button className="btn" disabled={!text.trim()}>
            {t.send}
          </button>
        </form>
      )}
      {err && <p className="text-xs text-red-500 px-4 pb-2">{err}</p>}
    </div>
  );
}

function MenuItem({ children, onClick }: { children: React.ReactNode; onClick: () => void }) {
  return (
    <button onClick={onClick} className="w-full text-start rounded-xl px-3 py-2 hover:bg-white/20">
      {children}
    </button>
  );
}
