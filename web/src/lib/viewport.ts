import { useEffect, useState } from "react";

/// The phone shell's height in an iOS Home Screen app, where WebKit sizes the page (and anything
/// fixed to it) short by the status bar's height when viewport-fit=cover is set (WebKit bug
/// 254868): the page stops above the bottom of the screen. Returns the full screen height in that
/// case only, and undefined everywhere else (Safari, other browsers, split screen on iPad, or once
/// WebKit fixes the bug), so the shell keeps filling the window with inset 0.
export function useStandaloneHeight(): number | undefined {
  const [height, setHeight] = useState<number | undefined>(undefined);
  useEffect(() => {
    const standalone = (navigator as Navigator & { standalone?: boolean }).standalone === true || window.matchMedia("(display-mode: standalone)").matches;
    if (!standalone) return;
    const probe = document.createElement("div");
    probe.style.cssText = "position:fixed;top:0;left:0;visibility:hidden;pointer-events:none;padding-top:env(safe-area-inset-top)";
    document.body.appendChild(probe);
    const measure = () => {
      const top = parseFloat(getComputedStyle(probe).paddingTop) || 0;
      const portrait = window.innerHeight >= window.innerWidth;
      const full = portrait ? Math.max(screen.width, screen.height) : Math.min(screen.width, screen.height);
      const short = window.innerHeight;
      // Wide screens (lg and up) scroll the whole page beside the sidebar: no shell to size.
      if (window.matchMedia("(min-width: 64rem)").matches) return setHeight(undefined);
      setHeight(top > 0 && short < full && Math.abs(short + top - full) <= 2 ? full : undefined);
    };
    measure();
    window.addEventListener("resize", measure);
    window.addEventListener("orientationchange", measure);
    return () => {
      window.removeEventListener("resize", measure);
      window.removeEventListener("orientationchange", measure);
      probe.remove();
    };
  }, []);
  return height;
}
