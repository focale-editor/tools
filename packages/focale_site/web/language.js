// Use only generated alternate URLs. Direct links always keep their language.
(() => {
  const menu = document.querySelector(".locale");
  const links = [...menu.querySelectorAll("a[hreflang]")];
  const preference = `focale-${document.documentElement.dataset.tool}.language`;
  const root = new URL(document.baseURI);
  const close = () => {
    menu.open = false;
  };

  document.addEventListener("click", (event) => {
    if (!menu.contains(event.target)) close();
  });
  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && menu.open) {
      close();
      menu.querySelector("summary").focus();
    }
  });
  menu.addEventListener("focusout", (event) => {
    if (event.relatedTarget && !menu.contains(event.relatedTarget)) close();
  });
  for (const link of links) {
    // New tabs, including middle clicks, must also honour the explicit choice.
    const choose = (event) => {
      if (event.button > 1) return;
      try {
        localStorage.setItem(preference, link.hreflang);
      } catch {
        // With storage disabled the explicit English choice must still work.
        if (link.href === root.href) link.search = "?lang=en";
      }
    };
    link.addEventListener("click", choose);
    link.addEventListener("auxclick", choose);
  }

  if (
    location.pathname !== root.pathname ||
    new URLSearchParams(location.search).get("lang") === "en"
  )
    return;
  let saved;
  try {
    saved = localStorage.getItem(preference);
  } catch {
    // Browsers may disable persistent storage.
  }
  let match = links.find((item) => item.hreflang === saved);
  for (const tag of navigator.languages) {
    if (match) break;
    try {
      const language = new Intl.Locale(tag);
      const code =
        language.language === "zh"
          ? "zh-" + (language.maximize().script === "Hant" ? "Hant" : "Hans")
          : language.language;
      match = links.find((item) => item.hreflang === code);
    } catch {
      continue;
    }
  }
  if (match && match.href !== root.href) {
    location.replace(match.href + location.search + location.hash);
  }
})();
