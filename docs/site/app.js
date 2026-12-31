/* ==========================================================================
   FolioZero Static Site — Bilingual Switch, System Theme & Vernier Preview
   ========================================================================== */

(function () {
  "use strict";

  var STORAGE_LANG = "foliozero_site_lang";
  var STORAGE_THEME = "foliozero_site_theme";
  var root = document.documentElement;

  var FILM_STOCKS = {
    "FZ-01": {
      code: "FZ-01",
      zhName: "零印 01 · 清负",
      enName: "Clean Neg",
      zhDesc: "干净克制的日间负片影调，青灰暗部带柔和 AgX 高光滚落，默认搭配「素棉日刊」。",
      enDesc: "Clean, restrained daylight negative rendering with calm slate shadows and AgX highlight roll-off. Default pairing for Warm Cotton."
    },
    "FZ-02": {
      code: "FZ-02",
      zhName: "零印 02 · 暖肤",
      enName: "Warm Skin",
      zhDesc: "自然琥珀暖调与细腻人像肤色宽容度，室内钨丝灯与黄昏街头表现温润，默认搭配「暗房黑刊」。",
      enDesc: "Natural amber warmth and gentle skin-tone latitude for tungsten interiors and dusk streets. Default pairing for Darkroom Noir."
    },
    "FZ-03": {
      code: "FZ-03",
      zhName: "零印 03 · 银盐",
      enName: "Silver Halide",
      zhDesc: "深邃青铜暗部与电影印片对比度，配细微红晕（Halation），默认搭配「银盐宽幅」2.35:1 帧序。",
      enDesc: "Deep bronze-teal shadows and theatrical print contrast with subtle halation. Default pairing for 2.35:1 Silver Scope."
    },
    "FZ-04": {
      code: "FZ-04",
      zhName: "零印 04 · 雾白",
      enName: "Airy Mist",
      zhDesc: "低对比柔和空气感与轻度黑柔（Pro-Mist）漫射，适合海边阴天、静物与极简留白画册。",
      enDesc: "Low-contrast airy atmosphere with delicate Pro-Mist bloom—crafted for overcast coasts, still life, and quiet whitespace zines."
    },
    "FZ-BW": {
      code: "FZ-BW",
      zhName: "零印 BW · 黑白",
      enName: "Mono Film",
      zhDesc: "暗房银盐黑白阶调与细密纸基颗粒，保留高光细节与沉稳黑场，适合纪实街拍与肖像。",
      enDesc: "Classic darkroom monochrome tonal curve with fine silver grain, deep blacks, and luminous highlights for documentary work."
    },
    "FZ-06": {
      code: "FZ-06",
      zhName: "零印 06 · 日光",
      enName: "Daylight",
      zhDesc: "通透明净的白瓷日光显影，色彩还原忠实克制，默认搭配「日光画报」现代衬线刊格。",
      enDesc: "Crisp porcelain daylight fidelity with honest, luminous color separation. Default pairing for Daylight Press."
    }
  };

  var state = {
    lang: root.getAttribute("data-active-lang") || "zh",
    theme: root.getAttribute("data-theme") || "system",
    stock: "FZ-01",
    intensity: 86
  };

  function getQueryParam(name) {
    try {
      return new URLSearchParams(window.location.search).get(name);
    } catch (_) {
      return null;
    }
  }

  function resolveInitialLang() {
    var q = getQueryParam("lang");
    if (q === "en" || q === "zh") return q;
    try {
      var saved = window.localStorage.getItem(STORAGE_LANG);
      if (saved === "en" || saved === "zh") return saved;
    } catch (_) {}
    var nav = (navigator.language || "zh").toLowerCase();
    return nav.indexOf("zh") === 0 ? "zh" : "en";
  }

  function resolveInitialTheme() {
    var q = getQueryParam("theme");
    if (q === "light" || q === "dark") return q;
    try {
      var saved = window.localStorage.getItem(STORAGE_THEME);
      if (saved === "light" || saved === "dark") return saved;
    } catch (_) {}
    return "system";
  }

  function effectiveTheme() {
    if (state.theme === "light" || state.theme === "dark") return state.theme;
    if (window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches) {
      return "dark";
    }
    return "light";
  }

  function applyLang(lang, persist) {
    state.lang = lang === "en" ? "en" : "zh";
    root.setAttribute("data-active-lang", state.lang);
    root.setAttribute("lang", state.lang === "en" ? "en" : "zh-Hans");

    var titleEl = document.querySelector("title");
    if (titleEl) {
      var nextTitle = titleEl.getAttribute(state.lang === "en" ? "data-title-en" : "data-title-zh");
      if (nextTitle) document.title = nextTitle;
    }

    var imgs = document.querySelectorAll("img[data-src-zh][data-src-en]");
    for (var i = 0; i < imgs.length; i++) {
      var img = imgs[i];
      var src = img.getAttribute(state.lang === "en" ? "data-src-en" : "data-src-zh");
      if (src && img.getAttribute("src") !== src) {
        img.setAttribute("src", src);
      }
      var alt = img.getAttribute(state.lang === "en" ? "data-alt-en" : "data-alt-zh");
      if (alt) img.setAttribute("alt", alt);
    }

    var langBtn = document.getElementById("lang-toggle");
    if (langBtn) {
      langBtn.textContent = state.lang === "zh" ? "EN" : "中文";
      langBtn.setAttribute(
        "aria-label",
        state.lang === "zh" ? "Switch to English" : "切换为简体中文"
      );
    }

    if (persist) {
      try {
        window.localStorage.setItem(STORAGE_LANG, state.lang);
      } catch (_) {}
    }

    renderVernier();
  }

  function applyTheme(theme, persist) {
    state.theme = theme;
    if (theme === "light" || theme === "dark") {
      root.setAttribute("data-theme", theme);
    } else {
      root.removeAttribute("data-theme");
    }

    if (persist) {
      try {
        if (theme === "light" || theme === "dark") {
          window.localStorage.setItem(STORAGE_THEME, theme);
        } else {
          window.localStorage.removeItem(STORAGE_THEME);
        }
      } catch (_) {}
    }

    updateThemeButton();
  }

  function updateThemeButton() {
    var btn = document.getElementById("theme-toggle");
    if (!btn) return;
    var active = effectiveTheme();
    var label = btn.querySelector(".theme-label");
    if (label) {
      label.textContent = active === "dark" ? "NIGHT" : "PAPER";
    }
    btn.setAttribute(
      "aria-label",
      active === "dark" ? "Switch to Paper Day light mode" : "Switch to Darkroom Night mode"
    );
  }

  function renderVernier() {
    var stock = FILM_STOCKS[state.stock] || FILM_STOCKS["FZ-01"];
    var labelEl = document.getElementById("vernier-active-label");
    var descEl = document.getElementById("vernier-caption");
    var sliderEl = document.getElementById("vernier-slider");
    if (!labelEl || !descEl || !sliderEl) return;

    var name = state.lang === "en" ? stock.enName : stock.zhName;
    labelEl.textContent = stock.code + " · " + state.intensity + "% · " + name;
    descEl.textContent = state.lang === "en" ? stock.enDesc : stock.zhDesc;
    sliderEl.value = String(state.intensity);

    var chips = document.querySelectorAll(".film-chip");
    for (var i = 0; i < chips.length; i++) {
      var chip = chips[i];
      var isCurrent = chip.getAttribute("data-stock") === stock.code;
      chip.classList.toggle("is-active", isCurrent);
      chip.setAttribute("aria-pressed", isCurrent ? "true" : "false");
    }
  }

  function initVernier() {
    var chips = document.querySelectorAll(".film-chip");
    for (var i = 0; i < chips.length; i++) {
      chips[i].addEventListener("click", function () {
        var code = this.getAttribute("data-stock");
        if (code && FILM_STOCKS[code]) {
          state.stock = code;
          renderVernier();
        }
      });
    }

    var slider = document.getElementById("vernier-slider");
    if (slider) {
      slider.addEventListener("input", function () {
        state.intensity = Number(this.value) || 0;
        renderVernier();
      });
    }
  }

  document.addEventListener("DOMContentLoaded", function () {
    applyLang(resolveInitialLang(), false);
    applyTheme(resolveInitialTheme(), false);
    initVernier();

    var langBtn = document.getElementById("lang-toggle");
    if (langBtn) {
      langBtn.addEventListener("click", function () {
        applyLang(state.lang === "zh" ? "en" : "zh", true);
      });
    }

    var themeBtn = document.getElementById("theme-toggle");
    if (themeBtn) {
      themeBtn.addEventListener("click", function () {
        var next = effectiveTheme() === "dark" ? "light" : "dark";
        applyTheme(next, true);
      });
    }

    if (window.matchMedia) {
      var mq = window.matchMedia("(prefers-color-scheme: dark)");
      if (mq.addEventListener) {
        mq.addEventListener("change", function () {
          if (state.theme === "system") updateThemeButton();
        });
      }
    }
  });
})();
