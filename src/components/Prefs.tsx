"use client";

import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { dict, type Dict, type Lang } from "@/lib/i18n";

type Theme = "light" | "dark";
type Ctx = {
  lang: Lang;
  theme: Theme;
  t: Dict;
  setLang: (l: Lang) => void;
  setTheme: (t: Theme) => void;
};

const PrefsCtx = createContext<Ctx | null>(null);

export function PrefsProvider({ children }: { children: ReactNode }) {
  const [lang, setLangState] = useState<Lang>("en");
  const [theme, setThemeState] = useState<Theme>("light");

  useEffect(() => {
    const l = localStorage.getItem("chatpro:lang") as Lang | null;
    const th = localStorage.getItem("chatpro:theme") as Theme | null;
    const prefersDark = window.matchMedia?.("(prefers-color-scheme: dark)").matches;
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (l === "ar" || l === "en") setLangState(l);
    setThemeState(th ?? (prefersDark ? "dark" : "light"));
  }, []);

  useEffect(() => {
    document.documentElement.lang = lang;
    document.documentElement.dir = lang === "ar" ? "rtl" : "ltr";
    document.documentElement.dataset.theme = theme;
  }, [lang, theme]);

  const setLang = useCallback((l: Lang) => {
    setLangState(l);
    localStorage.setItem("chatpro:lang", l);
  }, []);
  const setTheme = useCallback((t: Theme) => {
    setThemeState(t);
    localStorage.setItem("chatpro:theme", t);
  }, []);

  const value = useMemo<Ctx>(
    () => ({ lang, theme, t: dict[lang] as unknown as Dict, setLang, setTheme }),
    [lang, theme, setLang, setTheme],
  );
  return <PrefsCtx.Provider value={value}>{children}</PrefsCtx.Provider>;
}

export function usePrefs() {
  const c = useContext(PrefsCtx);
  if (!c) throw new Error("PrefsProvider missing");
  return c;
}
