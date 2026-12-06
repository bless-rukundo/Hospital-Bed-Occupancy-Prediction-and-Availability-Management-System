// Light / dark mode. The choice is saved in this browser; the first time, the computer's own setting is used.
// The colours themselves are CSS variables in index.css; charts read chartColors() because SVG needs real colours.
import { createContext, useContext, useEffect, useState, type ReactNode } from "react";

export type Theme = "light" | "dark";
const KEY = "hbopams-theme";

function firstTheme(): Theme {
  try {
    const saved = localStorage.getItem(KEY);
    if (saved === "light" || saved === "dark") return saved;
  } catch {
    // storage blocked (private window): fall back to the system setting
  }
  return window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
}

const ThemeContext = createContext<{ theme: Theme; toggle: () => void }>({ theme: "light", toggle: () => {} });

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [theme, setTheme] = useState<Theme>(firstTheme);
  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    try {
      localStorage.setItem(KEY, theme);
    } catch {
      // not saved; the app still works
    }
  }, [theme]);
  const toggle = () => setTheme((t) => (t === "light" ? "dark" : "light"));
  return <ThemeContext.Provider value={{ theme, toggle }}>{children}</ThemeContext.Provider>;
}

export const useTheme = () => useContext(ThemeContext);

// Chart colours per mode (series colours checked for colour-blind readers in both modes).
export function chartColors(theme: Theme) {
  return theme === "dark"
    ? { series: ["#338ced", "#e76624", "#00b894"], grid: "#2c323b", axis: "#4a525e", ink: "#e8eaed", ink2: "#9aa0a6",
        tooltipBg: "#1f242c", cursor: "rgba(255,255,255,0.06)" }
    : { series: ["#257de0", "#f47230", "#00b894"], grid: "#e7e7e7", axis: "#c2c2c2", ink: "#191919", ink2: "#666666",
        tooltipBg: "#ffffff", cursor: "rgba(0,0,0,0.04)" };
}
