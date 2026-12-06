// Languages: Kinyarwanda, English and French. Works like the light / dark switch: the choice is saved
// in this browser. Texts are in locales/*.ts; t("key", { name: value }) returns the text in the chosen
// language. Values stored in Oracle (AVAILABLE, EMERGENCY, NURSE...) never change; only what is shown.
import { createContext, Fragment, useContext, useEffect, useState, type ReactNode } from "react";
import { en, type Key } from "./locales/en";
import { fr } from "./locales/fr";
import { rw } from "./locales/rw";

export type Lang = "rw" | "en" | "fr";
export const languages: { code: Lang; name: string }[] = [
  { code: "rw", name: "Ikinyarwanda" },
  { code: "en", name: "English" },
  { code: "fr", name: "Français" },
];
const texts: Record<Lang, Record<Key, string>> = { en, fr, rw };
const STORAGE_KEY = "hbopams-language";

function firstLang(): Lang {
  try {
    const saved = localStorage.getItem(STORAGE_KEY);
    if (saved === "rw" || saved === "en" || saved === "fr") return saved;
  } catch {
    // storage blocked (private window): use English
  }
  return "en";
}

type Vars = Record<string, string | number | null | undefined>;

function translate(lang: Lang, key: Key, vars?: Vars): string {
  const text = texts[lang][key] ?? en[key];
  if (!vars) return text;
  return text.replace(/\{(\w+)\}/g, (_, name: string) => {
    const value = vars[name];
    return value === null || value === undefined ? "—" : String(value);
  });
}

type LanguageApi = {
  lang: Lang;
  setLang: (lang: Lang) => void;
  t: (key: Key, vars?: Vars) => string;
  // A stored value shown in the chosen language, e.g. tv("status", "AVAILABLE"). Unknown values stay as they are.
  tv: (group: string, value: unknown) => string;
  // A comma-separated list of role names, e.g. "NURSE, RECEPTIONIST".
  roles: (value: unknown) => string;
};

const LanguageContext = createContext<LanguageApi | null>(null);

export function LanguageProvider({ children }: { children: ReactNode }) {
  const [lang, setLang] = useState<Lang>(firstLang);
  useEffect(() => {
    document.documentElement.lang = lang;
    try {
      localStorage.setItem(STORAGE_KEY, lang);
    } catch {
      // not saved; the app still works
    }
  }, [lang]);

  const t = (key: Key, vars?: Vars) => translate(lang, key, vars);
  const tv = (group: string, value: unknown) => {
    const key = `${group}.${String(value ?? "")}`;
    return key in en ? translate(lang, key as Key) : String(value ?? "—");
  };
  const roles = (value: unknown) =>
    String(value ?? "").split(",").map((r) => r.trim()).filter(Boolean).map((r) => tv("role", r)).join(", ");

  return <LanguageContext.Provider value={{ lang, setLang, t, tv, roles }}>{children}</LanguageContext.Provider>;
}

export function useT(): LanguageApi {
  const api = useContext(LanguageContext);
  if (!api) throw new Error("useT must be used inside LanguageProvider");
  return api;
}

// Shows **text** in bold (used in the "how it works" explanations).
export function Rich({ text }: { text: string }) {
  return (
    <>
      {text.split("**").map((part, i) => (i % 2 === 1 ? <strong key={i}>{part}</strong> : <Fragment key={i}>{part}</Fragment>))}
    </>
  );
}
