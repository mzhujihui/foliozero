/**
 * FolioZero Dual-Mode Showcase & AG-UI 1.0 × A2UI v1.0 Protocol Inspector
 * Default: Experience Mode (Apple-grade zero-jargon interactive darkroom demo)
 * On-Demand: Protocol Inspector Mode (full 15-frame + 10-frame + 11 chaos tests)
 * Zero backend · Zero external CDN · Powered by canonical grading-engine.js & protocol-engine.js
 */

import { ASSET_SAMPLES, CATALOG_SPEC, SCENARIOS } from "./data/scenarios.js";
import {
  applyGradePlanWithUndo,
  clampGrade,
  computeGroupGradePlan,
  undoGradePlan,
} from "./grading-engine.js";
import {
  evaluatePrivacyPayload,
  evaluateUpstreamAction,
  getByJsonPointer,
  replaySessionToFrame,
} from "./protocol-engine.js";

const DEFAULT_HERO_TOKEN = "asset://kyoto_citywalk_01/kyoto_alley_hero";
const MUSEUM_TOKEN = "asset://kyoto_citywalk_01/museum_concrete_sky";
const CAFE_TOKEN = "asset://kyoto_citywalk_01/cafe_travertine_sun";
const NIGHT_TOKEN = "asset://kyoto_citywalk_01/lantern_rain_night";

const ORDERED_SAMPLE_TOKENS = [
  DEFAULT_HERO_TOKEN,
  MUSEUM_TOKEN,
  CAFE_TOKEN,
  NIGHT_TOKEN,
];

const DEFAULT_BASE_GRADE = Object.freeze({
  tempDeltaK: -650,
  contrast: 0.16,
  fade: 0.08,
  grain: 0.12,
});

const EXPERIENCE_GUARD_CASES = [
  "reject_host_chrome_hijack",
  "reject_raw_gps_coordinates",
];

const SPEEDS = [1, 1.8, 0.6];

const appState = {
  viewMode: "experience", // "experience" | "inspector"
  scenarioId: "kyoto_initial",
  frameIndex: SCENARIOS.kyoto_initial.events.length - 1,
  chaosCaseId: SCENARIOS.chaos_suite.cases[0]?.id ?? "",
  playing: false,
  playTimer: null,
  speedIdx: 0,
  showBoundaries: false,
  payloadOpen: false,
  compareOriginal: false,

  // Experience mode interactive state (seamlessly synced with Inspector mode)
  expRelayoutActive: false,
  expActiveStep: 0, // 0 = none, 1 | 2 | 3
  expGuardCaseId: null, // null | "reject_host_chrome_hijack" | "reject_raw_gps_coordinates"
  expGuardCursor: 0,
  expHeroPulse: false,

  // Local interactive darkroom state (zero network round-trips)
  kelvinDraft: -650,
  coverLockedOverride: true, // cover locked by default in experience preview; user can click to toggle
  workingFrames: structuredClone(SCENARIOS.kyoto_initial.outboundPayload.frames),
  undoStack: [],
  appliedCount: 0,
  lastComputeMs: 0,
  actionLog: [],
};

const el = {
  toggleViewBtn: document.getElementById("toggle-view-btn"),
  viewToggleLabel: document.getElementById("view-toggle-label"),
  themeToggleBtn: document.getElementById("theme-toggle-btn"),
  themeIcon: document.getElementById("theme-icon"),
  themeLabel: document.getElementById("theme-label"),

  // Experience Mode elements
  experienceView: document.getElementById("experience-view"),
  expZeroKbPill: document.getElementById("exp-zero-kb-pill"),
  expStylePill: document.getElementById("exp-style-pill"),
  expGuardSheet: document.getElementById("exp-guard-sheet"),
  expPhoneFolio: document.getElementById("exp-phone-folio"),
  expDarkroomDock: document.getElementById("exp-darkroom-dock"),
  expLeadKb: document.getElementById("exp-lead-kb"),
  expGuidedSteps: document.getElementById("exp-guided-steps"),
  expFeedback1: document.getElementById("exp-feedback-1"),
  expFeedback2: document.getElementById("exp-feedback-2"),
  expFeedback3: document.getElementById("exp-feedback-3"),
  expEvidenceBytes: document.getElementById("exp-evidence-bytes"),
  expEvidenceList: document.getElementById("exp-evidence-list"),
  expEvidenceFootnote: document.getElementById("exp-evidence-footnote"),
  openInspectorFromEvidence: document.getElementById("open-inspector-from-evidence"),

  // Inspector Mode elements
  inspectorView: document.getElementById("inspector-view"),
  backToExperienceBtn: document.getElementById("back-to-experience-btn"),
  scenarioSwitcher: document.getElementById("scenario-switcher"),
  toggleBoundariesBtn: document.getElementById("toggle-boundaries-btn"),

  privacyAuditBar: document.getElementById("privacy-audit-bar"),
  auditHeadline: document.getElementById("audit-headline"),
  auditBytes: document.getElementById("audit-bytes"),
  auditSubline: document.getElementById("audit-subline"),
  togglePayloadBtn: document.getElementById("toggle-payload-btn"),
  privacyPayloadDrawer: document.getElementById("privacy-payload-drawer"),
  copyPayloadBtn: document.getElementById("copy-payload-btn"),
  auditChecklist: document.getElementById("audit-checklist"),
  privacyPayloadJson: document.getElementById("privacy-payload-json"),

  chaosCasePanel: document.getElementById("chaos-case-panel"),
  chaosPassBadge: document.getElementById("chaos-pass-badge"),
  chaosCaseGroups: document.getElementById("chaos-case-groups"),

  frameCounter: document.getElementById("frame-counter"),
  playbackControls: document.getElementById("playback-controls"),
  btnPlay: document.getElementById("btn-play"),
  playIcon: document.getElementById("play-icon"),
  playLabel: document.getElementById("play-label"),
  btnPrev: document.getElementById("btn-prev"),
  btnStep: document.getElementById("btn-step"),
  btnReset: document.getElementById("btn-reset"),
  btnEnd: document.getElementById("btn-end"),
  btnSpeed: document.getElementById("btn-speed"),
  timelineProgress: document.getElementById("timeline-progress"),
  timelineList: document.getElementById("timeline-list"),

  jsonPanelTitle: document.getElementById("json-panel-title"),
  currentEventBadge: document.getElementById("current-event-badge"),
  copyFrameBtn: document.getElementById("copy-frame-btn"),
  currentFrameJson: document.getElementById("current-frame-json"),

  surfaceStatusDot: document.getElementById("surface-status-dot"),
  scenarioTitle: document.getElementById("scenario-title"),
  surfaceMetaPill: document.getElementById("surface-meta-pill"),
  scenarioDesc: document.getElementById("scenario-desc"),
  telemetryLatency: document.getElementById("telemetry-latency"),
  telemetrySync: document.getElementById("telemetry-sync"),

  relayoutBanner: document.getElementById("relayout-banner"),
  hostChromeRegion: document.getElementById("host-chrome-region"),
  a2uiSurfaceRoot: document.getElementById("a2ui-surface-root"),
  hostDarkroomRegion: document.getElementById("host-darkroom-region"),

  actionLogCard: document.getElementById("action-log-card"),
  actionLogJson: document.getElementById("action-log-json"),
  clearActionLogBtn: document.getElementById("clear-action-log-btn"),
  toast: document.getElementById("toast"),
};

function escapeHtml(str) {
  return String(str)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function highlightJson(obj) {
  const json = escapeHtml(JSON.stringify(obj, null, 2));
  return json.replace(
    /("(\\u[a-zA-Z0-9]{4}|\\[^u]|[^\\"])*"(\s*:)?|\b(true|false|null)\b|-?\d+(?:\.\d*)?(?:[eE][+-]?\d+)?)/g,
    (match) => {
      if (match.startsWith('"')) {
        return match.endsWith(":")
          ? `<span class="tok-key">${match}</span>`
          : `<span class="tok-str">${match}</span>`;
      }
      if (match === "true" || match === "false") {
        return `<span class="tok-bool">${match}</span>`;
      }
      if (match === "null") {
        return `<span class="tok-null">${match}</span>`;
      }
      return `<span class="tok-num">${match}</span>`;
    },
  );
}

let toastTimer = null;
function showToast(msg) {
  el.toast.textContent = msg;
  el.toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    el.toast.hidden = true;
  }, 2500);
}

/**
 * Maps a Kelvin delta (-1500..+1500) + grade vector to deterministic CSS filter preview.
 * Negative Kelvin -> cool Portra/cyan film balance; Positive Kelvin -> warm amber sunlight.
 */
function gradeToCssFilter(grade, bypass = false) {
  if (bypass || !grade) return "none";
  const k = Number(grade.tempDeltaK ?? 0);
  const contrastVal = 1 + Number(grade.contrast ?? 0) * 0.45;
  if (k === 0) {
    return `contrast(${contrastVal.toFixed(2)})`;
  }
  const ratio = Math.max(-1, Math.min(1, k / 1500));
  if (ratio < 0) {
    const amt = Math.abs(ratio);
    const hue = (-14 * amt).toFixed(1);
    const sat = (1 - 0.16 * amt).toFixed(2);
    const bright = (1 - 0.04 * amt).toFixed(2);
    return `saturate(${sat}) contrast(${contrastVal.toFixed(2)}) hue-rotate(${hue}deg) brightness(${bright})`;
  }
  const sepia = (0.28 * ratio).toFixed(2);
  const sat = (1 + 0.16 * ratio).toFixed(2);
  const bright = (1 + 0.03 * ratio).toFixed(2);
  return `sepia(${sepia}) saturate(${sat}) contrast(${contrastVal.toFixed(2)}) brightness(${bright})`;
}

function formatKelvin(k) {
  const num = Math.round(Number(k ?? 0));
  return `${num > 0 ? "+" : ""}${num}K`;
}

function formatKb(bytes) {
  return `${(bytes / 1024).toFixed(1)} KB`;
}

function getSampleMeta(assetToken) {
  return (
    ASSET_SAMPLES[assetToken] ?? {
      src: "./samples/kyoto-alley-hero.jpg",
      filename: "unknown.jpg",
      title: assetToken,
      enTitle: assetToken,
      cameraMeta: "35mm · Local Asset",
    }
  );
}

function computeBaseSurfaceForRelayout() {
  const baseReplay = replaySessionToFrame(
    SCENARIOS.kyoto_relayout.baseEvents,
    SCENARIOS.kyoto_relayout.baseEvents.length - 1,
    CATALOG_SPEC,
  );
  if (baseReplay.components.folio_root?.props) {
    baseReplay.components.folio_root.props.locked = true;
  }
  return baseReplay;
}

const CACHED_INITIAL_REPLAY = replaySessionToFrame(
  SCENARIOS.kyoto_initial.events,
  SCENARIOS.kyoto_initial.events.length - 1,
  CATALOG_SPEC,
);

const CACHED_RELAYOUT_REPLAY = replaySessionToFrame(
  SCENARIOS.kyoto_relayout.events,
  SCENARIOS.kyoto_relayout.events.length - 1,
  CATALOG_SPEC,
  computeBaseSurfaceForRelayout(),
);

const BASE_PRIVACY_AUDIT = evaluatePrivacyPayload(SCENARIOS.kyoto_initial.outboundPayload);

function getActiveChaosCase() {
  return (
    SCENARIOS.chaos_suite.cases.find((c) => c.id === appState.chaosCaseId) ??
    SCENARIOS.chaos_suite.cases[0]
  );
}

function getActiveEvents() {
  if (appState.scenarioId === "chaos_suite") {
    const c = getActiveChaosCase();
    return c.category === "stream" ? c.events : [];
  }
  return SCENARIOS[appState.scenarioId].events;
}

function getLiveGradePlan() {
  const t0 = performance.now();
  const refGrade = clampGrade({
    ...DEFAULT_BASE_GRADE,
    tempDeltaK: appState.kelvinDraft,
  });
  const plan = computeGroupGradePlan(appState.workingFrames, DEFAULT_HERO_TOKEN, {
    referenceGrade: refGrade,
  });
  const dt = performance.now() - t0;
  appState.lastComputeMs = Math.max(0.04, dt);
  return plan;
}

function recordUserAction(actionId, payload) {
  const entry = {
    threadId: "thread_kyoto_citywalk_01",
    surfaceId: "surf_kyoto_citywalk_01",
    actionId,
    payload,
    timestamp: Date.now(),
  };
  const check = evaluateUpstreamAction(entry);
  appState.actionLog.unshift({ ...entry, auditStatus: check.code });
  if (appState.actionLog.length > 8) appState.actionLog.pop();
  renderActionLog();
}

function applyDaylightSync(silentToast = false) {
  const plan = getLiveGradePlan();
  const { nextFrames, undoSnapshot } = applyGradePlanWithUndo(appState.workingFrames, plan);
  appState.workingFrames = nextFrames.map((f) =>
    f.assetToken === DEFAULT_HERO_TOKEN ? { ...f, manualGrade: { ...plan.referenceGrade } } : f,
  );
  appState.undoStack.push(undoSnapshot);
  appState.appliedCount += 1;
  recordUserAction("grade_strategy", {
    referenceAssetToken: DEFAULT_HERO_TOKEN,
    referenceGrade: plan.referenceGrade,
    apply: true,
    targetCount: plan.targets.length,
    excludedNightScene: true,
  });
  if (!silentToast) {
    showToast(
      `已同步 ${formatKelvin(plan.referenceGrade.tempDeltaK)} 到 ${plan.targets.length} 张日景，雨夜灯笼原色保留`,
    );
  }
  return plan;
}

function undoLastSync(silentToast = false) {
  const snap = appState.undoStack.pop();
  if (!snap) return false;
  appState.workingFrames = undoGradePlan(appState.workingFrames, snap);
  appState.appliedCount = Math.max(0, appState.appliedCount - 1);
  recordUserAction("undo_grade", { restoredSnapshotId: snap.snapshotId });
  if (!silentToast) {
    showToast("已一键撤销同组调色同步，恢复至上一快照");
  }
  return true;
}

function stopPlayback() {
  appState.playing = false;
  if (appState.playTimer) {
    clearInterval(appState.playTimer);
    appState.playTimer = null;
  }
  updatePlayButton();
}

function startPlayback() {
  const events = getActiveEvents();
  if (events.length === 0) return;
  if (appState.frameIndex >= events.length - 1) {
    appState.frameIndex = 0;
  }
  appState.playing = true;
  updatePlayButton();
  const intervalMs = Math.round(700 / SPEEDS[appState.speedIdx]);
  clearInterval(appState.playTimer);
  appState.playTimer = setInterval(() => {
    const list = getActiveEvents();
    if (appState.frameIndex >= list.length - 1) {
      stopPlayback();
      return;
    }
    appState.frameIndex += 1;
    renderAll();
  }, intervalMs);
}

function updatePlayButton() {
  el.playIcon.innerHTML = appState.playing
    ? `<svg width="11" height="11" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/></svg>`
    : `<svg width="11" height="11" viewBox="0 0 24 24" fill="currentColor"><polygon points="6,4 20,12 6,20"/></svg>`;
  el.playLabel.textContent = appState.playing ? "暂停" : "播放";
}

function updateThemeUI() {
  const theme = document.documentElement.getAttribute("data-theme") || "dark";
  const isDark = theme === "dark";
  el.themeLabel.textContent = isDark ? "纸感浅色" : "暗房黑";
  el.themeIcon.innerHTML = isDark
    ? `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/></svg>`
    : `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>`;
}

function updateViewModeUI() {
  const isInspector = appState.viewMode === "inspector";
  document.documentElement.setAttribute("data-view", appState.viewMode);
  el.experienceView.hidden = isInspector;
  el.inspectorView.hidden = !isInspector;
  el.toggleViewBtn.setAttribute("aria-pressed", String(isInspector));
  el.viewToggleLabel.textContent = isInspector
    ? "协议透视（已展开）"
    : "协议透视（AG-UI / A2UI）";
  if (!isInspector) {
    stopPlayback();
    document.body.classList.remove("show-boundaries");
  } else {
    document.body.classList.toggle("show-boundaries", appState.showBoundaries);
  }
}

function switchViewMode(nextMode, options = {}) {
  appState.viewMode = nextMode;
  if (nextMode === "inspector") {
    if (options.scenarioId) {
      appState.scenarioId = options.scenarioId;
      if (options.chaosCaseId) {
        appState.chaosCaseId = options.chaosCaseId;
      }
      if (appState.scenarioId === "chaos_suite") {
        const c = getActiveChaosCase();
        appState.frameIndex = c.category === "stream" ? c.events.length - 1 : 0;
      } else {
        appState.frameIndex = SCENARIOS[appState.scenarioId].events.length - 1;
      }
    } else if (appState.expGuardCaseId) {
      appState.scenarioId = "chaos_suite";
      appState.chaosCaseId = appState.expGuardCaseId;
      const c = getActiveChaosCase();
      appState.frameIndex = c.category === "stream" ? c.events.length - 1 : 0;
    } else if (appState.expRelayoutActive) {
      appState.scenarioId = "kyoto_relayout";
      appState.frameIndex = SCENARIOS.kyoto_relayout.events.length - 1;
    }
  }
  updateViewModeUI();
  renderAll();
  window.scrollTo({ top: 0, behavior: "smooth" });
}

function getEffectiveFrameGrade(assetToken, livePlan) {
  if (assetToken === DEFAULT_HERO_TOKEN) {
    return livePlan.referenceGrade;
  }
  const working = appState.workingFrames.find((f) => f.assetToken === assetToken);
  return working?.manualGrade ?? null;
}

function isCoverLocked(heroProps) {
  if (appState.viewMode === "inspector" && appState.scenarioId === "kyoto_relayout") {
    return true;
  }
  if (appState.coverLockedOverride !== null) return appState.coverLockedOverride;
  return Boolean(heroProps?.locked);
}

/* ==========================================================================
   MODE 1: Experience Mode Rendering & Interactive Guide Logic
   ========================================================================== */

function evaluateExperienceGuardCase(caseId) {
  const c = SCENARIOS.chaos_suite.cases.find((item) => item.id === caseId);
  if (!c) return null;
  if (c.category === "privacy") {
    const audit = evaluatePrivacyPayload(c.payload);
    return {
      caseId: c.id,
      shortLabel: c.shortLabel,
      code: audit.code,
      title: audit.title,
      explanation: audit.explanation,
      badge: "隐私防火墙 · 整批拦截",
    };
  }
  const replay = replaySessionToFrame(c.events, c.events.length - 1, CATALOG_SPEC);
  const v = replay.violations[0];
  return {
    caseId: c.id,
    shortLabel: c.shortLabel,
    code: v?.code ?? c.expectedError,
    title: v?.title ?? c.title,
    explanation: v?.explanation ?? c.subtitle,
    badge: "宿主原子回滚 · FallbackErrorCard",
  };
}

function renderExperienceMode(livePlan) {
  const kbLabel = formatKb(BASE_PRIVACY_AUDIT.payloadBytes);
  el.expLeadKb.textContent = kbLabel;
  el.expEvidenceBytes.textContent = `0 B 原图 · ${kbLabel} 摘要`;
  el.expEvidenceFootnote.textContent = `另有 ${BASE_PRIVACY_AUDIT.culledCount} 张连拍重复/模糊废片已在端侧自动折叠，未进入画册`;

  const activeReplay = appState.expRelayoutActive ? CACHED_RELAYOUT_REPLAY : CACHED_INITIAL_REPLAY;
  const isMinimal = appState.expRelayoutActive;
  const heroProps = activeReplay.components.folio_root?.props ?? {};
  const splitProps = activeReplay.components.split_midday?.props ?? {};
  const noteProps =
    activeReplay.components.note_opening?.props ??
    activeReplay.components.note_midday?.props ??
    {};
  const palette = getByJsonPointer(activeReplay.dataModel, "/palette") ?? [
    "#2D3236",
    "#7A848C",
    "#C9B99F",
    "#E8E3DA",
    "#C86D2E",
  ];

  // Top pills inside phone mockup
  const guardResult = appState.expGuardCaseId
    ? evaluateExperienceGuardCase(appState.expGuardCaseId)
    : null;
  el.expZeroKbPill.classList.toggle("guard-active", Boolean(guardResult));
  el.expZeroKbPill.innerHTML = guardResult
    ? `<span class="pulse-dot" aria-hidden="true"></span><span>越权已拦截 · 0 损坏</span>`
    : `<span class="pulse-dot" aria-hidden="true"></span><span>0 KB 原图上传</span>`;

  el.expStylePill.textContent = isMinimal ? "极简留白风" : "经典杂志";
  el.expStylePill.classList.toggle("minimal", isMinimal);

  // Guard sheet overlay when Step 3 is triggered
  if (guardResult) {
    el.expGuardSheet.hidden = false;
    el.expGuardSheet.innerHTML = `
      <div class="phone-guard-card">
        <div class="phone-guard-head">
          <span class="phone-guard-tag">${escapeHtml(guardResult.badge)}</span>
          <span class="phone-guard-safe">✓ 原画册零损坏</span>
        </div>
        <h4 class="phone-guard-title">${escapeHtml(guardResult.title)}</h4>
        <div class="phone-guard-code">${escapeHtml(guardResult.code)}</div>
        <p class="phone-guard-desc">${escapeHtml(guardResult.explanation)}</p>
        <div class="phone-guard-actions">
          <button type="button" class="phone-guard-btn primary" id="exp-dismiss-guard">
            收起并继续浏览原画册
          </button>
          <button type="button" class="phone-guard-btn" id="exp-switch-guard">
            再试另一种越权
          </button>
        </div>
      </div>
    `;
    document.getElementById("exp-dismiss-guard")?.addEventListener("click", () => {
      appState.expGuardCaseId = null;
      if (appState.expActiveStep === 3) appState.expActiveStep = 0;
      renderAll();
    });
    document.getElementById("exp-switch-guard")?.addEventListener("click", () => {
      triggerExperienceStep(3);
    });
  } else {
    el.expGuardSheet.hidden = true;
    el.expGuardSheet.innerHTML = "";
  }

  // Phone Folio Content
  const heroSample = getSampleMeta(DEFAULT_HERO_TOKEN);
  const heroLocked = Boolean(appState.coverLockedOverride);
  const heroGrade = livePlan.referenceGrade;
  const heroFilter = gradeToCssFilter(heroGrade, appState.compareOriginal);

  const splitItems = Array.isArray(splitProps.items) && splitProps.items.length >= 2
    ? splitProps.items
    : [
        { assetToken: MUSEUM_TOKEN, caption: "午间清水混凝土庭院" },
        { assetToken: CAFE_TOKEN, caption: "午后斜阳洞石咖啡馆" },
      ];

  const nightSample = getSampleMeta(NIGHT_TOKEN);
  const nightProtectedActive = appState.appliedCount > 0 || appState.expActiveStep === 1;

  el.expPhoneFolio.className = `phone-folio-body ${isMinimal ? "density-minimal" : ""} ${
    guardResult ? "dimmed" : ""
  }`;
  el.expPhoneFolio.innerHTML = `
    <article class="phone-hero ${appState.expHeroPulse ? "highlight-pulse" : ""}">
      <img
        id="exp-hero-img"
        src="${heroSample.src}"
        alt="${escapeHtml(heroSample.title)}"
        style="filter: ${heroFilter};"
      />
      <div class="phone-hero-overlay">
        <div class="phone-hero-top">
          <span class="phone-hud-chip" id="exp-hero-hud">
            ${appState.compareOriginal ? "原图对照 · 0K" : `${formatKelvin(heroGrade.tempDeltaK)} · 35mm`}
          </span>
          <button
            type="button"
            class="phone-lock-chip ${heroLocked ? "locked" : ""}"
            id="exp-lock-toggle"
            title="点击切换封面锁图保护"
          >
            ${heroLocked ? "🔒 已锁定封面" : "🔓 锁定封面"}
          </button>
        </div>
        <div>
          <div class="phone-hero-kicker">${escapeHtml(heroProps.issueLabel ?? "KYOTO · 35MM EDITION")}</div>
          <h2 class="phone-hero-title">${escapeHtml(heroProps.title ?? "KYOTO AFTER RAIN")}</h2>
          <p class="phone-hero-sub">${escapeHtml(heroProps.subtitle ?? "石板雨痕、清水混凝土与雨夜灯笼的一日漫步")}</p>
        </div>
      </div>
    </article>

    <div class="phone-palette-strip" aria-label="CoreImage 5 色色板">
      <span class="phone-palette-label">5 色色板</span>
      <div class="phone-swatches">
        ${palette
          .slice(0, 5)
          .map(
            (hex) => `
          <span class="phone-swatch" title="${escapeHtml(hex)}">
            <span class="phone-swatch-dot" style="background: ${escapeHtml(hex)};"></span>
            <span class="phone-swatch-hex">${escapeHtml(hex)}</span>
          </span>`,
          )
          .join("")}
      </div>
    </div>

    <section class="phone-split-card ${isMinimal ? "minimal-framed" : ""}">
      <div class="phone-split-head">
        <span class="phone-split-title">${escapeHtml(splitProps.title ?? "午间建筑与斜阳咖啡")}</span>
        <span class="phone-split-meta">${isMinimal ? "极简留白装裱" : "非对称双页"}</span>
      </div>
      <div class="phone-split-grid ${isMinimal ? "minimal" : ""}">
        ${splitItems
          .map((item) => {
            const sample = getSampleMeta(item.assetToken);
            const appliedGrade = getEffectiveFrameGrade(item.assetToken, livePlan);
            const targetMatch = livePlan.targets.find((t) => t.assetToken === item.assetToken);
            const filterCss = gradeToCssFilter(appliedGrade, appState.compareOriginal);
            return `
              <figure class="phone-split-item">
                <img src="${sample.src}" alt="${escapeHtml(sample.title)}" style="filter: ${filterCss};" />
                ${
                  appliedGrade
                    ? `<span class="phone-sync-badge">${formatKelvin(appliedGrade.tempDeltaK)}${
                        targetMatch && targetMatch.dampingFactor < 1
                          ? ` ×${targetMatch.dampingFactor}`
                          : ""
                      }</span>`
                    : ""
                }
                <figcaption>${escapeHtml(item.caption ?? sample.title)}</figcaption>
              </figure>`;
          })
          .join("")}
      </div>
      <p class="phone-footnote">
        ${escapeHtml(
          noteProps.body ??
            "清晨湿润石板巷定下冷调基色，午间混凝土几何光影与午后斜阳依次展开呼吸感。",
        )}
      </p>
    </section>

    <article class="phone-night-card ${nightProtectedActive ? "protected" : ""}" id="exp-night-card">
      <img src="${nightSample.src}" alt="${escapeHtml(nightSample.title)}" style="filter: none;" />
      <div class="phone-night-overlay">
        <div class="phone-night-copy">
          <span class="phone-night-title">${escapeHtml(nightSample.title)}</span>
          <span class="phone-night-sub">20:00-20:30 · 3100K 暖光灯笼</span>
        </div>
        <span class="night-protect-badge">
          ${nightProtectedActive ? "✦ 夜景保护 · 原色保留" : "夜景自动豁免"}
        </span>
      </div>
    </article>
  `;

  document.getElementById("exp-lock-toggle")?.addEventListener("click", () => {
    appState.coverLockedOverride = !appState.coverLockedOverride;
    recordUserAction(appState.coverLockedOverride ? "lock_cover" : "unlock_cover", {
      assetToken: DEFAULT_HERO_TOKEN,
    });
    showToast(
      appState.coverLockedOverride
        ? "已锁定封面主图（后续重排不会覆盖封面）"
        : "已解除封面锁定",
    );
    renderAll();
  });

  // Seamless Halide-Style Darkroom Dock
  const k = appState.kelvinDraft;
  const pct = ((k + 1500) / 3000) * 100;
  const toneClass = k > 0 ? "warm" : k < 0 ? "cool" : "neutral";
  const canUndo = appState.undoStack.length > 0;

  el.expDarkroomDock.innerHTML = `
    <div class="dock-top-row">
      <div class="dock-title-col">
        <span class="dock-kicker">HALIDE · LOCAL KELVIN VERNIER</span>
        <span class="dock-title">色温游标 · 0 网络请求</span>
      </div>
      <div class="dock-readout-row">
        <button
          type="button"
          class="dock-compare-btn ${appState.compareOriginal ? "active" : ""}"
          id="exp-btn-compare"
        >
          ${appState.compareOriginal ? "看调色" : "比原图"}
        </button>
        <span class="dock-kelvin ${toneClass}" id="exp-kelvin-readout">${formatKelvin(k)}</span>
      </div>
    </div>

    <div class="vernier-wrap">
      <div class="vernier-track">
        <div class="vernier-center-mark"></div>
        <div class="vernier-needle ${toneClass}" id="exp-vernier-needle" style="left: ${pct}%;"></div>
        <input
          type="range"
          class="vernier-input"
          id="exp-kelvin-slider"
          min="-1500"
          max="1500"
          step="25"
          value="${k}"
          aria-label="端侧色温游标 -1500K 到 +1500K"
        />
      </div>
      <div class="vernier-scale">
        <span>-1500K 冷青</span>
        <span>-650K</span>
        <span>0K 原色</span>
        <span>+750K</span>
        <span>+1500K 暖阳</span>
      </div>
    </div>

    <div class="dock-btn-row-full">
      <button type="button" class="dock-btn-primary" id="exp-btn-apply">
        应用到日景（${livePlan.targets.length} 张）
      </button>
      <button type="button" class="dock-btn-secondary" id="exp-btn-undo" ${canUndo ? "" : "disabled"}>
        一键撤销${canUndo ? ` (${appState.undoStack.length})` : ""}
      </button>
    </div>

    <button
      type="button"
      class="dock-btn-relayout ${isMinimal ? "is-minimal" : ""}"
      id="exp-btn-relayout"
    >
      <span>${isMinimal ? "✦ 当前：极简留白（点此切回经典画册）" : "原地重排（保留封面）"}</span>
    </button>
  `;

  document.getElementById("exp-kelvin-slider")?.addEventListener("input", (e) => {
    appState.kelvinDraft = Number(e.target.value);
    appState.compareOriginal = false;
    updateExperienceLiveSlider();
  });

  document.getElementById("exp-btn-compare")?.addEventListener("click", () => {
    appState.compareOriginal = !appState.compareOriginal;
    renderAll();
  });

  document.getElementById("exp-btn-apply")?.addEventListener("click", () => {
    appState.expGuardCaseId = null;
    applyDaylightSync(false);
    appState.expActiveStep = 1;
    renderAll();
  });

  document.getElementById("exp-btn-undo")?.addEventListener("click", () => {
    if (undoLastSync(false)) {
      if (appState.appliedCount === 0 && appState.expActiveStep === 1) {
        appState.expActiveStep = 0;
      }
      renderAll();
    }
  });

  document.getElementById("exp-btn-relayout")?.addEventListener("click", () => {
    appState.expGuardCaseId = null;
    if (!appState.expRelayoutActive) {
      appState.coverLockedOverride = true;
      appState.expRelayoutActive = true;
      appState.expActiveStep = 2;
      recordUserAction("relayout_narrative", {
        targetStyle: "minimal_whitespace",
        preserveLockedCover: true,
      });
      showToast(`已原地重排为「极简留白风」，封面与 ${formatKelvin(appState.kelvinDraft)} 手调色温完整保留`);
    } else {
      appState.expRelayoutActive = false;
      if (appState.expActiveStep === 2) appState.expActiveStep = 0;
      showToast("已切回经典杂志画册，封面与色温继续保留");
    }
    renderAll();
  });

  // Update 3-Step Guide Cards active & live feedback
  renderExperienceGuideCards(livePlan, guardResult);

  // Live 0-Byte Privacy Evidence Card
  renderExperienceEvidenceList(livePlan);
}

function renderExperienceGuideCards(livePlan, guardResult) {
  const stepCards = el.expGuidedSteps.querySelectorAll(".guide-card");
  stepCards.forEach((card) => {
    const num = Number(card.getAttribute("data-exp-step"));
    card.classList.toggle("active", appState.expActiveStep === num);
  });

  // Step 1 feedback
  if (appState.expActiveStep === 1 || appState.appliedCount > 0) {
    const cafeTarget = livePlan.targets.find((t) => t.assetToken === CAFE_TOKEN);
    el.expFeedback1.hidden = false;
    el.expFeedback1.textContent = `✓ 已同步 2 张日景（庭院 ${formatKelvin(
      livePlan.referenceGrade.tempDeltaK,
    )} · 咖啡馆 ${formatKelvin(cafeTarget?.appliedGrade?.tempDeltaK ?? -553)} ×0.85），雨夜灯笼原色保留`;
  } else {
    el.expFeedback1.hidden = true;
  }

  // Step 2 feedback
  if (appState.expActiveStep === 2 || appState.expRelayoutActive) {
    el.expFeedback2.hidden = false;
    el.expFeedback2.textContent = `✓ 已切换「极简留白风」，🔒 锁定封面与 ${formatKelvin(
      appState.kelvinDraft,
    )} 手调参数纹丝不动`;
  } else {
    el.expFeedback2.hidden = true;
  }

  // Step 3 feedback
  if (guardResult) {
    el.expFeedback3.hidden = false;
    el.expFeedback3.textContent = `✓ 已拦截「${guardResult.shortLabel}」（${guardResult.code}），左侧已亮兜底卡且原画册 0 损坏`;
  } else {
    el.expFeedback3.hidden = true;
  }
}

function renderExperienceEvidenceList(livePlan) {
  const targetMap = new Map(livePlan.targets.map((t) => [t.assetToken, t]));

  el.expEvidenceList.innerHTML = ORDERED_SAMPLE_TOKENS.map((tok) => {
    const sample = getSampleMeta(tok);
    const frame = appState.workingFrames.find((f) => f.assetToken === tok);
    const primaryHex = frame?.dominantPalette?.[2] ?? frame?.dominantPalette?.[0] ?? "#888888";
    const isHero = tok === DEFAULT_HERO_TOKEN;
    const isNight = tok === NIGHT_TOKEN;
    const appliedGrade = getEffectiveFrameGrade(tok, livePlan);
    const target = targetMap.get(tok);

    let statusText = "";
    let pillTone = "";
    if (isHero) {
      statusText = `${appState.coverLockedOverride ? "已锁定" : "主图"} · ${formatKelvin(
        livePlan.referenceGrade.tempDeltaK,
      )}`;
      pillTone = "accent-sky";
    } else if (isNight) {
      statusText = appState.appliedCount > 0 ? "夜景保护 · 原色保留" : "夜景自动排除";
      pillTone = "accent-amber";
    } else if (appliedGrade) {
      statusText =
        target && target.dampingFactor < 1
          ? `已同步 ${formatKelvin(appliedGrade.tempDeltaK)} (×${target.dampingFactor})`
          : `已同步 ${formatKelvin(appliedGrade.tempDeltaK)}`;
      pillTone = "accent-sky";
    } else if (frame?.sceneCategory === "golden_hour") {
      statusText = "跨光影 ×0.85 待同步";
    } else {
      statusText = "日景可同步";
    }

    const thumbFilter = isNight ? "none" : gradeToCssFilter(appliedGrade, appState.compareOriginal);

    return `
      <div class="evidence-row ${isNight ? "night-row" : ""}">
        <div class="evidence-thumb">
          <img src="${sample.src}" alt="${escapeHtml(sample.title)}" style="filter: ${thumbFilter};" />
        </div>
        <span class="evidence-arrow" aria-hidden="true">→</span>
        <div class="evidence-tags-wrap">
          <span class="evidence-name">${escapeHtml(sample.title)}</span>
          <span class="evidence-summary-pill ${pillTone}">
            <span class="evidence-dot" style="background: ${escapeHtml(primaryHex)};"></span>
            <span>${escapeHtml(frame?.sceneCategory ?? "daylight")} · ${escapeHtml(primaryHex)} · ${escapeHtml(statusText)}</span>
          </span>
        </div>
      </div>
    `;
  }).join("");
}

function updateExperienceLiveSlider() {
  const plan = getLiveGradePlan();
  const k = appState.kelvinDraft;
  const pct = ((k + 1500) / 3000) * 100;
  const toneClass = k > 0 ? "warm" : k < 0 ? "cool" : "neutral";

  const needle = document.getElementById("exp-vernier-needle");
  if (needle) {
    needle.style.left = `${pct}%`;
    needle.className = `vernier-needle ${toneClass}`;
  }
  const readout = document.getElementById("exp-kelvin-readout");
  if (readout) {
    readout.textContent = formatKelvin(k);
    readout.className = `dock-kelvin ${toneClass}`;
  }
  const heroImg = document.getElementById("exp-hero-img");
  if (heroImg) {
    heroImg.style.filter = gradeToCssFilter(plan.referenceGrade, false);
  }
  const heroHud = document.getElementById("exp-hero-hud");
  if (heroHud) {
    heroHud.textContent = `${formatKelvin(k)} · 35mm`;
  }
  renderExperienceEvidenceList(plan);
}

function triggerExperienceStep(stepNum) {
  if (stepNum === 1) {
    appState.expGuardCaseId = null;
    appState.compareOriginal = false;
    appState.kelvinDraft = -650;
    applyDaylightSync(true);
    appState.expActiveStep = 1;
    appState.expHeroPulse = false;
    showToast("已设 -650K 并同步 2 张日景，雨夜灯笼已自动排除保护");
    renderAll();
    document.getElementById("exp-night-card")?.scrollIntoView({ behavior: "smooth", block: "nearest" });
    return;
  }

  if (stepNum === 2) {
    appState.expGuardCaseId = null;
    appState.compareOriginal = false;
    appState.coverLockedOverride = true;
    appState.expRelayoutActive = true;
    appState.expActiveStep = 2;
    appState.expHeroPulse = true;
    recordUserAction("relayout_narrative", {
      targetStyle: "minimal_whitespace",
      preserveLockedCover: true,
      preservedKelvin: appState.kelvinDraft,
    });
    showToast(`已锁定封面并原地切换极简留白风，${formatKelvin(appState.kelvinDraft)} 手调色温 0 丢失`);
    renderAll();
    setTimeout(() => {
      appState.expHeroPulse = false;
      document.querySelector(".phone-hero")?.classList.remove("highlight-pulse");
    }, 900);
    return;
  }

  if (stepNum === 3) {
    const caseId = EXPERIENCE_GUARD_CASES[appState.expGuardCursor % EXPERIENCE_GUARD_CASES.length];
    appState.expGuardCursor += 1;
    appState.expGuardCaseId = caseId;
    appState.expActiveStep = 3;
    appState.expHeroPulse = false;
    const res = evaluateExperienceGuardCase(caseId);
    showToast(`宿主防火墙已拦截「${res?.shortLabel ?? "AI 越权"}」，原画册零损坏`);
    renderAll();
    el.expGuardSheet.scrollIntoView({ behavior: "smooth", block: "nearest" });
  }
}

/* ==========================================================================
   MODE 2: Developer Protocol Inspector Mode (All Original Features Preserved)
   ========================================================================== */

function renderScenarioSwitcher() {
  const order = ["kyoto_initial", "kyoto_relayout", "chaos_suite"];
  el.scenarioSwitcher.innerHTML = order
    .map((id) => {
      const s = SCENARIOS[id];
      const active = appState.scenarioId === id ? "active" : "";
      return `<button type="button" class="scenario-tab ${active}" data-scenario="${id}">${escapeHtml(s.tabLabel)}</button>`;
    })
    .join("");
}

function renderPrivacyAuditBar() {
  let payload = SCENARIOS.kyoto_initial.outboundPayload;
  if (appState.scenarioId === "chaos_suite") {
    const activeCase = getActiveChaosCase();
    if (activeCase.category === "privacy") {
      payload = activeCase.payload;
    }
  }
  const audit = evaluatePrivacyPayload(payload);
  el.privacyAuditBar.classList.toggle("blocked", !audit.passed);
  el.auditHeadline.textContent = audit.passed
    ? "0 Bytes Raw Image"
    : `BLOCKED · ${audit.code}`;
  el.auditBytes.textContent = `${audit.payloadBytes.toLocaleString()} B 脱敏语义 JSON`;
  el.auditSubline.textContent = audit.passed
    ? `Host Chrome · PrivacyAuditSheet 已确认外发 ${audit.frameCount} 帧摘要（${audit.eligibleCount} 帧入册，${audit.culledCount} 帧端侧预筛折叠）`
    : audit.explanation;

  const checks = [
    { label: "0 B Raw Image", ok: !audit.details.some((d) => d.includes("FORBIDDEN_IMAGE")) },
    { label: "0 Raw GPS", ok: !audit.details.some((d) => d.includes("FORBIDDEN_GPS")) },
    { label: "Opaque asset://", ok: !audit.details.some((d) => d.includes("INVALID_ASSET_TOKEN")) },
    { label: "userConfirmedAudit", ok: !audit.details.some((d) => d.includes("AUDIT_NOT_CONFIRMED")) },
    { label: "Strict Schema Keys", ok: !audit.details.some((d) => d.includes("UNKNOWN_OR_FORBIDDEN_KEY")) },
  ];
  el.auditChecklist.innerHTML = checks
    .map((c) => `<span class="check-chip ${c.ok ? "" : "fail"}">${c.ok ? "✓" : "✕"} ${c.label}</span>`)
    .join("");

  el.privacyPayloadJson.innerHTML = highlightJson(payload);
}

function renderChaosCasePanel() {
  const isChaos = appState.scenarioId === "chaos_suite";
  el.chaosCasePanel.hidden = !isChaos;
  if (!isChaos) return;

  const cases = SCENARIOS.chaos_suite.cases;
  const groups = [
    { key: "privacy", label: "A. 隐私防火墙外发反例 (4 项)" },
    { key: "stream", label: "B. AG-UI 1.0 / A2UI v1.0 下行流反例 (6 项)" },
    { key: "action", label: "C. 上行离散动作反例 (1 项)" },
  ];

  el.chaosPassBadge.textContent = `${cases.length} / ${cases.length} 确定性拦截`;
  el.chaosCaseGroups.innerHTML = groups
    .map((g) => {
      const items = cases.filter((c) => c.category === g.key);
      return `
        <div class="chaos-group-row">
          <span class="chaos-group-label">${g.label}</span>
          <div class="chaos-chips">
            ${items
              .map(
                (c) => `
                <button type="button" class="chaos-chip ${c.id === appState.chaosCaseId ? "active" : ""}" data-chaos-id="${c.id}">
                  <span class="chip-ok">●</span>
                  <span>${escapeHtml(c.shortLabel)}</span>
                </button>`,
              )
              .join("")}
          </div>
        </div>`;
    })
    .join("");
}

function renderTimeline(replayState) {
  const isChaos = appState.scenarioId === "chaos_suite";
  const activeChaos = isChaos ? getActiveChaosCase() : null;

  if (isChaos && activeChaos.category !== "stream") {
    el.playbackControls.style.visibility = "hidden";
    el.frameCounter.textContent = activeChaos.category === "privacy" ? "Pre-flight Audit" : "Upstream POST";
    el.timelineProgress.style.width = "100%";

    const audit =
      activeChaos.category === "privacy"
        ? evaluatePrivacyPayload(activeChaos.payload)
        : evaluateUpstreamAction(activeChaos.action);

    el.timelineList.innerHTML = `
      <div class="timeline-item violated active">
        <span class="seq-tag">GATE</span>
        <div class="timeline-body">
          <span class="event-badge tone-danger">${activeChaos.category === "privacy" ? "PRIVACY FIREWALL" : "UPSTREAM ACTION GUARD"}</span>
          <span class="event-summary">${escapeHtml(activeChaos.title)} — ${escapeHtml(audit.code)}</span>
        </div>
        <span class="violation-pill">BLOCKED</span>
      </div>`;

    el.jsonPanelTitle.textContent =
      activeChaos.category === "privacy" ? "被拦截的违规外发载荷" : "被拦截的上行 userAction";
    el.currentEventBadge.textContent = audit.code;
    el.currentFrameJson.innerHTML = highlightJson(
      activeChaos.category === "privacy" ? activeChaos.payload : activeChaos.action,
    );
    return;
  }

  el.playbackControls.style.visibility = "visible";
  const events = getActiveEvents();
  const total = events.length;
  const idx = Math.max(0, Math.min(appState.frameIndex, total - 1));
  el.frameCounter.textContent = `Frame ${idx + 1} / ${total}`;
  el.timelineProgress.style.width = total > 0 ? `${((idx + 1) / total) * 100}%` : "0%";
  el.btnPrev.disabled = idx <= 0;
  el.btnStep.disabled = idx >= total - 1;

  el.timelineList.innerHTML = replayState.frameSummaries
    .map((f, i) => {
      const classes = ["timeline-item"];
      if (i === idx) classes.push("active");
      if (i > idx) classes.push("future");
      if (f.violation) classes.push("violated");
      return `
        <button type="button" class="${classes.join(" ")}" data-frame-index="${i}">
          <span class="seq-tag">#${String(f.seq ?? i + 1).padStart(2, "0")}</span>
          <div class="timeline-body">
            <span class="event-badge tone-${f.violation ? "danger" : f.tone}">${escapeHtml(f.badge)}</span>
            <span class="event-summary">${escapeHtml(f.summary)}</span>
          </div>
          ${f.violation ? `<span class="violation-pill">BLOCKED</span>` : ""}
        </button>`;
    })
    .join("");

  const currentEvent = events[idx];
  el.jsonPanelTitle.textContent = "当前帧完整 JSON";
  el.currentEventBadge.textContent = currentEvent
    ? `seq=${currentEvent.seq} · ${currentEvent.type}`
    : "NONE";
  el.currentFrameJson.innerHTML = currentEvent ? highlightJson(currentEvent) : "{}";

  const activeRow = el.timelineList.querySelector(".timeline-item.active");
  if (activeRow && typeof activeRow.scrollIntoView === "function") {
    activeRow.scrollIntoView({ block: "nearest" });
  }
}

function renderA2UIComponent(nodeId, replayState, livePlan) {
  const entry = replayState.components[nodeId];
  if (!entry) return "";
  const { compName, props } = entry;
  const tag = `A2UI EDITORIAL · ${compName}`;

  if (compName === "HeroSpread") {
    const sample = getSampleMeta(props.assetToken);
    const locked = isCoverLocked(props);
    const heroGrade = livePlan.referenceGrade;
    const filterCss = gradeToCssFilter(heroGrade, appState.compareOriginal);
    const childrenHtml = (props.children ?? [])
      .map((cid) => renderA2UIComponent(cid, replayState, livePlan))
      .join("");

    return `
      <article class="hero-spread" data-layer-tag="${tag}">
        <img
          id="hero-preview-img"
          src="${sample.src}"
          alt="${escapeHtml(sample.title)}"
          style="filter: ${filterCss};"
        />
        <div class="hero-vignette">
          <div class="hero-top-bar">
            <span class="hero-hud-badge" id="hero-grade-hud">
              ${appState.compareOriginal ? "原图对照 · 0K" : `${formatKelvin(heroGrade.tempDeltaK)} · ${sample.cameraMeta}`}
            </span>
            <button
              type="button"
              class="hero-lock-btn ${locked ? "locked" : ""}"
              id="hero-lock-toggle"
              title="切换封面锁图保护状态（记录精简上行 userAction）"
            >
              ${locked ? "🔒 已锁定封面" : "🔓 锁定封面"}
            </button>
          </div>
          <div>
            <div class="hero-kicker">${escapeHtml(props.issueLabel ?? "FOLIOZERO EDITION")}</div>
            <h2 class="hero-title">${escapeHtml(props.title)}</h2>
            ${props.subtitle ? `<p class="hero-sub">${escapeHtml(props.subtitle)}</p>` : ""}
          </div>
        </div>
      </article>
      ${childrenHtml}
    `;
  }

  if (compName === "EditorialNote") {
    const alignClass = props.align === "center" ? "align-center" : "";
    return `
      <div class="editorial-note-card ${alignClass}" data-layer-tag="${tag}">
        ${props.kicker ? `<div class="note-kicker">${escapeHtml(props.kicker)}</div>` : ""}
        ${props.headline ? `<h3 class="note-headline">${escapeHtml(props.headline)}</h3>` : ""}
        <p class="note-body">${escapeHtml(props.body)}</p>
      </div>
    `;
  }

  if (compName === "SectionDivider") {
    const spacious = props.style === "spacious" ? "spacious" : "";
    return `
      <div class="section-divider ${spacious}" data-layer-tag="${tag}">
        <span class="section-divider-line"></span>
        <span class="section-divider-label">${escapeHtml(props.label)}${props.timeBucket ? ` · ${escapeHtml(props.timeBucket)}` : ""}</span>
        <span class="section-divider-line"></span>
      </div>
    `;
  }

  if (compName === "SplitSpread") {
    const isMinimal = props.layout === "minimal_framed";
    const items = Array.isArray(props.items) ? props.items : [];
    return `
      <section class="split-spread-wrap ${isMinimal ? "minimal-framed" : ""}" data-layer-tag="${tag}">
        <div class="split-head">
          <span class="split-title">${escapeHtml(props.title ?? "Split Spread")}</span>
          ${props.caption ? `<span class="split-caption">${escapeHtml(props.caption)}</span>` : ""}
        </div>
        <div class="split-grid ${isMinimal ? "minimal" : ""}">
          ${items
            .map((it) => {
              const sample = getSampleMeta(it.assetToken);
              const frameMeta = appState.workingFrames.find((f) => f.assetToken === it.assetToken);
              const appliedGrade = getEffectiveFrameGrade(it.assetToken, livePlan);
              const targetMatch = livePlan.targets.find((t) => t.assetToken === it.assetToken);
              const filterCss = gradeToCssFilter(appliedGrade, appState.compareOriginal);
              return `
                <figure class="split-figure">
                  <img src="${sample.src}" alt="${escapeHtml(sample.title)}" style="filter: ${filterCss};" />
                  <span class="scene-tag">${escapeHtml((frameMeta?.sceneCategory ?? "daylight").toUpperCase())}</span>
                  ${
                    appliedGrade
                      ? `<span class="sync-applied-tag">已同步 ${formatKelvin(appliedGrade.tempDeltaK)} (×${targetMatch?.dampingFactor ?? 1})</span>`
                      : ""
                  }
                  <figcaption>
                    <span>${escapeHtml(it.caption ?? sample.title)}</span>
                    <span class="mono">${escapeHtml(frameMeta?.capturedTimeBucket ?? "")}</span>
                  </figcaption>
                </figure>`;
            })
            .join("")}
        </div>
      </section>
    `;
  }

  if (compName === "PaletteStrip") {
    const palette = getByJsonPointer(replayState.dataModel, props.palettePath) ?? [];
    const showHex = props.showHexLabels !== false;
    return `
      <div class="palette-strip-card" data-layer-tag="${tag}">
        <div class="palette-meta-col">
          <span class="palette-title">${escapeHtml(props.title ?? "5-Color Palette")}</span>
          <span class="palette-caption">${escapeHtml(props.caption ?? "CoreImage On-Device Palette Extraction")}</span>
        </div>
        <div class="swatches-row">
          ${palette
            .map(
              (hex) => `
              <span class="swatch-item ${showHex ? "" : "compact"}" title="${escapeHtml(hex)}">
                <span class="swatch-dot" style="background: ${escapeHtml(hex)};"></span>
                ${showHex ? `<span class="swatch-hex">${escapeHtml(hex)}</span>` : ""}
              </span>`,
            )
            .join("")}
        </div>
      </div>
    `;
  }

  if (compName === "FilmStrip") {
    const frames = getByJsonPointer(replayState.dataModel, props.itemsPath) ?? [];
    const visible = frames.slice(0, props.maxVisible ?? 6);
    return `
      <section class="filmstrip-card" data-layer-tag="${tag}">
        <div class="split-head">
          <span class="split-title">${escapeHtml(props.title ?? "Contact Sheet")}</span>
          ${props.caption ? `<span class="split-caption">${escapeHtml(props.caption)}</span>` : ""}
        </div>
        <div class="filmstrip-grid">
          ${visible
            .map((fr) => {
              const sample = getSampleMeta(fr.assetToken);
              const isNight = fr.sceneCategory === "night_scene";
              const isHero = fr.assetToken === DEFAULT_HERO_TOKEN;
              const effectiveGrade = getEffectiveFrameGrade(fr.assetToken, livePlan);
              const filterCss = gradeToCssFilter(effectiveGrade, appState.compareOriginal);
              const badgeText = isHero
                ? isCoverLocked(replayState.components.folio_root?.props)
                  ? "🔒 主图"
                  : "主图"
                : isNight
                  ? "夜景保护"
                  : effectiveGrade
                    ? formatKelvin(effectiveGrade.tempDeltaK)
                    : "日景";
              return `
                <div class="film-cell ${isNight ? "night-protected" : ""}">
                  <div class="film-thumb">
                    <img src="${sample.src}" alt="${escapeHtml(sample.title)}" style="filter: ${filterCss};" />
                    <span class="film-badge ${isNight ? "night" : ""}">${badgeText}</span>
                  </div>
                  <div class="film-meta">
                    <span class="film-stop">${escapeHtml(sample.title)}</span>
                    <span class="film-time">${escapeHtml(fr.capturedTimeBucket)}</span>
                  </div>
                </div>`;
            })
            .join("")}
        </div>
      </section>
    `;
  }

  if (compName === "GradeStrategyCard") {
    const syncTokens = new Map(livePlan.targets.map((t) => [t.assetToken, t]));
    const nightEx = livePlan.excluded.find((e) => e.reasonCode === "AUTO_EXCLUDED_NIGHT_SCENE");

    return `
      <section class="strategy-card" data-layer-tag="${tag}">
        <div class="strategy-head">
          <span class="strategy-title">✦ ${escapeHtml(props.title ?? "同组调色对齐建议")}</span>
          <span class="strategy-algo">grading-engine.mjs · ${livePlan.targets.length} 同步 / ${livePlan.excluded.length} 排除</span>
        </div>
        <p class="strategy-summary">
          主图色温偏移 <strong>${formatKelvin(livePlan.referenceGrade.tempDeltaK)}</strong>：可确定性同步至
          <strong>${livePlan.targets.length} 张日景/黄金时刻</strong>（跨光影自动 ×${livePlan.crossLightingDamping} 阻尼），
          已自动排除 <strong>1 张雨夜灯笼图</strong>（保护暖光暗部）与 2 张端侧预筛淘汰帧。
        </p>
        <div class="strategy-thumbs">
          ${ORDERED_SAMPLE_TOKENS.map((tok) => {
            const sample = getSampleMeta(tok);
            const isHero = tok === DEFAULT_HERO_TOKEN;
            const target = syncTokens.get(tok);
            const isNight = nightEx && nightEx.assetToken === tok;
            const previewGrade = isHero
              ? livePlan.referenceGrade
              : target
                ? target.appliedGrade
                : null;
            const filterCss = gradeToCssFilter(previewGrade, appState.compareOriginal);
            const label = isHero
              ? `主图 ${formatKelvin(livePlan.referenceGrade.tempDeltaK)}`
              : target
                ? `同步 ${formatKelvin(target.appliedGrade.tempDeltaK)} (×${target.dampingFactor})`
                : "夜景自动排除";
            return `
              <div class="sthumb ${isNight ? "excluded-night" : ""}">
                <img src="${sample.src}" alt="${escapeHtml(sample.title)}" style="filter: ${filterCss};" />
                <span class="sthumb-tag">${label}</span>
              </div>`;
          }).join("")}
        </div>
        ${
          props.showExcludedReasons !== false
            ? `<div class="strategy-reasons">
                ${livePlan.excluded
                  .map(
                    (ex) => `
                    <div class="reason-row">
                      <span>${escapeHtml(ex.reason)}</span>
                      <span class="reason-code">${escapeHtml(ex.reasonCode)}</span>
                    </div>`,
                  )
                  .join("")}
              </div>`
            : ""
        }
      </section>
    `;
  }

  return "";
}

function renderDarkroomDeck(livePlan) {
  const k = appState.kelvinDraft;
  const pct = ((k + 1500) / 3000) * 100;
  const toneClass = k > 0 ? "warm" : k < 0 ? "cool" : "neutral";
  const canUndo = appState.undoStack.length > 0;
  const targetCount = livePlan.targets.length;

  el.hostDarkroomRegion.innerHTML = `
    <section class="darkroom-deck" data-layer-tag="HOST CHROME · DarkroomGradingDeck + StrategySuggestionBar">
      <div class="deck-head">
        <div class="deck-label-group">
          <span class="deck-kicker">HOST CHROME · DARKROOM VERNIER DIAL (-1500K .. +1500K)</span>
          <span class="deck-title">端侧交互式色温游标刻度尺（实时 CSS Filter + 真实 grading-engine 计算）</span>
        </div>
        <div class="kelvin-readout">
          <button
            type="button"
            class="btn-secondary ${appState.compareOriginal ? "active" : ""}"
            id="btn-compare-original"
          >
            ${appState.compareOriginal ? "返回调色视图" : "对比原图"}
          </button>
          <span class="kelvin-val ${toneClass}" id="kelvin-val-readout">${formatKelvin(k)}</span>
        </div>
      </div>

      <div class="vernier-wrap">
        <div class="vernier-track">
          <div class="vernier-center-mark"></div>
          <div class="vernier-needle ${toneClass}" id="vernier-needle" style="left: ${pct}%;"></div>
          <input
            type="range"
            class="vernier-input"
            id="kelvin-slider"
            min="-1500"
            max="1500"
            step="25"
            value="${k}"
            aria-label="色温游标刻度尺 -1500K 到 +1500K"
          />
        </div>
        <div class="vernier-scale">
          <span>-1500K 冷青胶片</span>
          <span>-650K 默认</span>
          <span>0K 原色</span>
          <span>+750K 暖阳</span>
          <span>+1500K 琥珀</span>
        </div>
      </div>

      <div class="deck-actions">
        <div class="deck-btn-row">
          <button type="button" class="btn-ivory" id="btn-apply-grade">
            应用到日景（${targetCount} 张 · 排除夜景）
          </button>
          <button type="button" class="btn-secondary" id="btn-undo-grade" ${canUndo ? "" : "disabled"}>
            一键撤销${canUndo ? ` (${appState.undoStack.length})` : ""}
          </button>
          <button type="button" class="btn-secondary" id="btn-reset-kelvin">
            恢复 -650K
          </button>
        </div>
        <span class="deck-status-note" id="deck-status-note">
          ${
            appState.appliedCount > 0
              ? `✓ 已同步至 ${targetCount} 张日景/黄金时刻 · 夜景灯笼图受保护`
              : "拖动游标实时重算 · 0ms 网络请求"
          }
        </span>
      </div>
    </section>
  `;

  const slider = document.getElementById("kelvin-slider");
  slider?.addEventListener("input", (e) => {
    appState.kelvinDraft = Number(e.target.value);
    appState.compareOriginal = false;
    updateLiveGradingFeedback();
  });

  document.getElementById("btn-compare-original")?.addEventListener("click", () => {
    appState.compareOriginal = !appState.compareOriginal;
    renderAll();
  });

  document.getElementById("btn-apply-grade")?.addEventListener("click", () => {
    applyDaylightSync(false);
    renderAll();
  });

  document.getElementById("btn-undo-grade")?.addEventListener("click", () => {
    if (undoLastSync(false)) renderAll();
  });

  document.getElementById("btn-reset-kelvin")?.addEventListener("click", () => {
    appState.kelvinDraft = -650;
    appState.compareOriginal = false;
    renderAll();
  });
}

function updateLiveGradingFeedback() {
  const plan = getLiveGradePlan();
  const k = appState.kelvinDraft;
  const pct = ((k + 1500) / 3000) * 100;
  const toneClass = k > 0 ? "warm" : k < 0 ? "cool" : "neutral";

  const needle = document.getElementById("vernier-needle");
  if (needle) {
    needle.style.left = `${pct}%`;
    needle.className = `vernier-needle ${toneClass}`;
  }
  const readout = document.getElementById("kelvin-val-readout");
  if (readout) {
    readout.textContent = formatKelvin(k);
    readout.className = `kelvin-val ${toneClass}`;
  }
  const heroImg = document.getElementById("hero-preview-img");
  if (heroImg) {
    heroImg.style.filter = gradeToCssFilter(plan.referenceGrade, false);
  }
  const heroHud = document.getElementById("hero-grade-hud");
  if (heroHud) {
    const sample = getSampleMeta(DEFAULT_HERO_TOKEN);
    heroHud.textContent = `${formatKelvin(k)} · ${sample.cameraMeta}`;
  }
  const replay = computeCurrentReplay();
  if (replay && replay.components.grade_strategy_card) {
    const oldCard = el.a2uiSurfaceRoot.querySelector(".strategy-card");
    if (oldCard) {
      const tmp = document.createElement("div");
      tmp.innerHTML = renderA2UIComponent("grade_strategy_card", replay, plan).trim();
      if (tmp.firstElementChild) oldCard.replaceWith(tmp.firstElementChild);
    }
  }
  el.telemetryLatency.textContent = `${appState.lastComputeMs.toFixed(2)} ms`;
  el.telemetrySync.textContent = `${plan.targets.length} / 1 夜景`;
}

function renderChaosFallbackView(activeCase, replayState) {
  let code = activeCase.expectedError;
  let title = activeCase.title;
  let explanation = activeCase.subtitle;
  let detail = "";
  let badge = "HOST CHROME · FallbackErrorCard（确定性安全降级）";

  if (activeCase.category === "privacy") {
    const audit = evaluatePrivacyPayload(activeCase.payload);
    code = audit.code;
    title = audit.title;
    explanation = audit.explanation;
    detail = audit.details.join(" | ");
    badge = "HOST CHROME · PrivacyAuditSheet（零原图防火墙拦截）";
  } else if (activeCase.category === "action") {
    const res = evaluateUpstreamAction(activeCase.action);
    code = res.code;
    title = res.title;
    explanation = res.explanation;
    detail = res.details.join(" | ");
    badge = "HOST CHROME · FallbackErrorCard（上行全量回传拦截）";
  } else if (replayState?.violations?.length) {
    const v = replayState.violations[0];
    code = v.code;
    title = v.title;
    explanation = v.explanation;
    detail = `Frame #${v.frameIndex + 1} (seq=${v.seq}) · ${v.detail}`;
  } else {
    el.a2uiSurfaceRoot.innerHTML = `
      <div class="surface-waiting" data-layer-tag="HOST CHROME · Protocol Guard Active">
        当前位于第 ${appState.frameIndex + 1} 帧（尚未抵达违规帧）。点击左侧 <strong>「终态」</strong> 或 <strong>「单步」</strong> 触发 <code>${escapeHtml(activeCase.expectedError)}</code> 拦截。
      </div>
      ${renderChaosMatrixHtml()}
    `;
    bindChaosMatrixClicks();
    return;
  }

  el.a2uiSurfaceRoot.innerHTML = `
    <div class="fallback-error-card" data-layer-tag="HOST CHROME · FallbackErrorCard">
      <span class="fallback-badge">${escapeHtml(badge)}</span>
      <h2 class="fallback-title">${escapeHtml(title)}</h2>
      <div class="fallback-code">ERROR_CODE: ${escapeHtml(code)}</div>
      <p class="fallback-desc">${escapeHtml(explanation)}</p>
      <div class="fallback-detail">${escapeHtml(detail)}</div>
    </div>
    ${renderChaosMatrixHtml()}
  `;
  bindChaosMatrixClicks();
}

function renderChaosMatrixHtml() {
  const cases = SCENARIOS.chaos_suite.cases;
  return `
    <div class="chaos-matrix">
      <div class="chaos-matrix-title">全部 11 项混沌与防火墙反例验证总览（点击任意一项即时复现）</div>
      <div class="chaos-matrix-grid">
        ${cases
          .map(
            (c, i) => `
            <div class="matrix-item ${c.id === appState.chaosCaseId ? "active" : ""}" data-matrix-id="${c.id}" title="${escapeHtml(c.expectedError)}">
              <span>${i + 1}. ${escapeHtml(c.shortLabel)}</span>
              <span class="matrix-item-code">✓ ${escapeHtml(c.expectedError)}</span>
            </div>`,
          )
          .join("")}
      </div>
    </div>
  `;
}

function bindChaosMatrixClicks() {
  el.a2uiSurfaceRoot.querySelectorAll("[data-matrix-id]").forEach((node) => {
    node.addEventListener("click", () => {
      selectChaosCase(node.getAttribute("data-matrix-id"));
    });
  });
}

function renderActionLog() {
  el.actionLogCard.hidden = appState.actionLog.length === 0;
  if (appState.actionLog.length > 0) {
    el.actionLogJson.innerHTML = highlightJson(appState.actionLog);
  }
}

function computeCurrentReplay() {
  const isChaos = appState.scenarioId === "chaos_suite";
  if (isChaos) {
    const activeCase = getActiveChaosCase();
    if (activeCase.category !== "stream") return null;
    return replaySessionToFrame(activeCase.events, appState.frameIndex, CATALOG_SPEC);
  }
  const baseState =
    appState.scenarioId === "kyoto_relayout" ? computeBaseSurfaceForRelayout() : null;
  return replaySessionToFrame(
    SCENARIOS[appState.scenarioId].events,
    appState.frameIndex,
    CATALOG_SPEC,
    baseState,
  );
}

function renderInspectorMode(livePlan) {
  renderScenarioSwitcher();
  renderPrivacyAuditBar();
  renderChaosCasePanel();

  const scenario = SCENARIOS[appState.scenarioId];
  const isChaos = appState.scenarioId === "chaos_suite";
  const replayState = computeCurrentReplay();

  renderTimeline(replayState);

  el.scenarioTitle.textContent = isChaos
    ? `混沌自测 · ${getActiveChaosCase().title}`
    : scenario.title;
  el.scenarioDesc.textContent = isChaos
    ? getActiveChaosCase().subtitle
    : scenario.description;
  el.surfaceMetaPill.textContent = isChaos
    ? getActiveChaosCase().expectedError
    : `${CATALOG_SPEC.catalogId} · ${replayState?.surfaceTheme ?? "editorial_classic"}`;

  const status = isChaos
    ? getActiveChaosCase().category !== "stream" || replayState?.status === "blocked"
      ? "blocked"
      : "streaming"
    : replayState?.status ?? "idle";
  el.surfaceStatusDot.className = `status-dot ${status}`;
  el.telemetryLatency.textContent = `${appState.lastComputeMs.toFixed(2)} ms`;
  el.telemetrySync.textContent = `${livePlan.targets.length} / 1 夜景`;

  if (appState.scenarioId === "kyoto_relayout") {
    const patched = Boolean(replayState?.dataModel?.layoutMeta?.narrativeStyle === "minimal_whitespace");
    el.relayoutBanner.hidden = false;
    el.relayoutBanner.innerHTML = `
      <div>
        <strong>Patch-in-Place 保护已生效：</strong>
        ${
          patched
            ? "已完成极简留白原地重排（editorial_classic → minimal_whitespace），锁定封面与 -650K 手调参数 100% 原样保留。"
            : "准备执行增量重排：封面主图已锁定且携带 -650K 手调参数，播放至第 8–9 帧观察原地无损切换。"
        }
      </div>
      <div class="relayout-pills">
        <span class="mono-pill success">🔒 kyoto_alley_hero</span>
        <span class="mono-pill success">-650K Preserved</span>
      </div>
    `;
  } else {
    el.relayoutBanner.hidden = true;
  }

  if (!isChaos && replayState && (replayState.reasoningSteps.length > 0 || replayState.assistantText)) {
    const parts = [];
    if (replayState.reasoningSteps.length > 0) {
      parts.push(`
        <details class="reasoning-fold" data-layer-tag="HOST CHROME · ReasoningTrace">
          <summary>✦ AG-UI 策展推理轨迹（${replayState.reasoningSteps.length} 步 · foliozero.reasoning.v1）</summary>
          <ol class="reasoning-list">
            ${replayState.reasoningSteps.map((s) => `<li>${escapeHtml(s)}</li>`).join("")}
          </ol>
        </details>
      `);
    }
    if (replayState.assistantText) {
      parts.push(`
        <div class="assistant-banner" data-layer-tag="HOST CHROME · AssistantSummary">
          <strong>Curator:</strong>${escapeHtml(replayState.assistantText)}
        </div>
      `);
    }
    el.hostChromeRegion.innerHTML = parts.join("");
  } else {
    el.hostChromeRegion.innerHTML = "";
  }

  if (isChaos) {
    el.a2uiSurfaceRoot.className = "a2ui-surface-root";
    el.hostDarkroomRegion.hidden = true;
    el.hostDarkroomRegion.innerHTML = "";
    renderChaosFallbackView(getActiveChaosCase(), replayState);
  } else {
    el.hostDarkroomRegion.hidden = false;
    const isMinimal = replayState?.surfaceTheme === "minimal_whitespace";
    el.a2uiSurfaceRoot.className = `a2ui-surface-root ${isMinimal ? "density-minimal" : ""}`;

    if (replayState?.surfaceReady && replayState.rootId && replayState.components[replayState.rootId]) {
      el.a2uiSurfaceRoot.innerHTML = renderA2UIComponent(
        replayState.rootId,
        replayState,
        livePlan,
      );
      document.getElementById("hero-lock-toggle")?.addEventListener("click", () => {
        if (appState.scenarioId === "kyoto_relayout") {
          showToast("Patch-in-Place 重排模式下封面已锁定以演示锁图保护");
          return;
        }
        const nextLocked = !isCoverLocked(replayState.components.folio_root?.props);
        appState.coverLockedOverride = nextLocked;
        recordUserAction(nextLocked ? "lock_cover" : "unlock_cover", {
          assetToken: DEFAULT_HERO_TOKEN,
        });
        showToast(nextLocked ? "已锁定封面主图（后续重排不可覆盖）" : "已解除封面锁定");
        renderAll();
      });
    } else {
      el.a2uiSurfaceRoot.innerHTML = `
        <div class="surface-waiting">
          正在回放 AG-UI 1.0 事件流（当前第 ${appState.frameIndex + 1} 帧）… 推进至 <code>updateComponents</code> 帧即可看到 A2UI v1.0 暗房杂志画布逐层生长。
        </div>
      `;
    }

    renderDarkroomDeck(livePlan);
  }

  renderActionLog();
}

function renderAll() {
  const livePlan = getLiveGradePlan();
  if (appState.viewMode === "experience") {
    renderExperienceMode(livePlan);
  } else {
    renderInspectorMode(livePlan);
  }
}

function selectScenario(id) {
  stopPlayback();
  appState.scenarioId = id;
  appState.compareOriginal = false;
  if (id === "chaos_suite") {
    const c = getActiveChaosCase();
    appState.frameIndex = c.category === "stream" ? c.events.length - 1 : 0;
  } else {
    appState.frameIndex = SCENARIOS[id].events.length - 1;
  }
  renderAll();
}

function selectChaosCase(caseId) {
  stopPlayback();
  appState.chaosCaseId = caseId;
  const c = getActiveChaosCase();
  appState.frameIndex = c.category === "stream" ? c.events.length - 1 : 0;
  renderAll();
}

// Topbar & View Switching Listeners
el.toggleViewBtn.addEventListener("click", () => {
  switchViewMode(appState.viewMode === "experience" ? "inspector" : "experience");
});

el.openInspectorFromEvidence.addEventListener("click", () => {
  switchViewMode("inspector");
});

el.backToExperienceBtn.addEventListener("click", () => {
  switchViewMode("experience");
});

el.themeToggleBtn.addEventListener("click", () => {
  const cur = document.documentElement.getAttribute("data-theme") || "dark";
  const next = cur === "dark" ? "light" : "dark";
  document.documentElement.setAttribute("data-theme", next);
  try {
    localStorage.setItem("foliozero-inspector-theme", next);
  } catch (_e) {
    // ignore storage errors
  }
  updateThemeUI();
});

// Experience Mode 3-Step Guide Cards
el.expGuidedSteps.addEventListener("click", (e) => {
  const card = e.target.closest("[data-exp-step]");
  if (!card) return;
  triggerExperienceStep(Number(card.getAttribute("data-exp-step")));
});

// Inspector Mode Event Listeners
el.scenarioSwitcher.addEventListener("click", (e) => {
  const btn = e.target.closest("[data-scenario]");
  if (!btn) return;
  selectScenario(btn.getAttribute("data-scenario"));
});

el.chaosCaseGroups.addEventListener("click", (e) => {
  const btn = e.target.closest("[data-chaos-id]");
  if (!btn) return;
  selectChaosCase(btn.getAttribute("data-chaos-id"));
});

el.timelineList.addEventListener("click", (e) => {
  const item = e.target.closest("[data-frame-index]");
  if (!item) return;
  stopPlayback();
  appState.frameIndex = Number(item.getAttribute("data-frame-index"));
  renderAll();
});

el.togglePayloadBtn.addEventListener("click", () => {
  appState.payloadOpen = !appState.payloadOpen;
  el.privacyPayloadDrawer.hidden = !appState.payloadOpen;
  el.togglePayloadBtn.setAttribute("aria-expanded", String(appState.payloadOpen));
  el.togglePayloadBtn.textContent = appState.payloadOpen ? "收起外发载荷" : "查看外发载荷";
});

el.copyPayloadBtn.addEventListener("click", async () => {
  const text = el.privacyPayloadJson.textContent ?? "";
  try {
    await navigator.clipboard.writeText(text);
    showToast("已复制脱敏外发语义 JSON");
  } catch {
    showToast("复制失败，请手动选中复制");
  }
});

el.copyFrameBtn.addEventListener("click", async () => {
  const text = el.currentFrameJson.textContent ?? "";
  try {
    await navigator.clipboard.writeText(text);
    showToast("已复制当前帧 JSON");
  } catch {
    showToast("复制失败，请手动选中复制");
  }
});

el.btnPlay.addEventListener("click", () => {
  if (appState.playing) stopPlayback();
  else startPlayback();
});

el.btnPrev.addEventListener("click", () => {
  stopPlayback();
  if (appState.frameIndex > 0) {
    appState.frameIndex -= 1;
    renderAll();
  }
});

el.btnStep.addEventListener("click", () => {
  stopPlayback();
  const events = getActiveEvents();
  if (appState.frameIndex < events.length - 1) {
    appState.frameIndex += 1;
    renderAll();
  }
});

el.btnReset.addEventListener("click", () => {
  stopPlayback();
  appState.frameIndex = 0;
  renderAll();
});

el.btnEnd.addEventListener("click", () => {
  stopPlayback();
  const events = getActiveEvents();
  appState.frameIndex = Math.max(0, events.length - 1);
  renderAll();
});

el.btnSpeed.addEventListener("click", () => {
  appState.speedIdx = (appState.speedIdx + 1) % SPEEDS.length;
  el.btnSpeed.textContent = `${SPEEDS[appState.speedIdx]}x`;
  if (appState.playing) {
    startPlayback();
  }
});

el.toggleBoundariesBtn.addEventListener("click", () => {
  appState.showBoundaries = !appState.showBoundaries;
  document.body.classList.toggle("show-boundaries", appState.showBoundaries);
  el.toggleBoundariesBtn.setAttribute("aria-pressed", String(appState.showBoundaries));
});

el.clearActionLogBtn.addEventListener("click", () => {
  appState.actionLog = [];
  renderActionLog();
});

// Keyboard shortcuts (active in Protocol Inspector Mode)
window.addEventListener("keydown", (e) => {
  if (appState.viewMode !== "inspector") return;
  if (e.target && ["INPUT", "TEXTAREA", "SELECT"].includes(e.target.tagName)) return;
  if (e.code === "Space") {
    e.preventDefault();
    if (appState.playing) stopPlayback();
    else startPlayback();
  } else if (e.code === "ArrowRight") {
    e.preventDefault();
    el.btnStep.click();
  } else if (e.code === "ArrowLeft") {
    e.preventDefault();
    el.btnPrev.click();
  }
});

// Deep-linking support:
// Default: Experience Mode (?view=experience, ?step=1|2|3)
// Developer Inspector: ?view=inspector or ?mode=initial|relayout|chaos&case=<id>
let initialExpStep = 0;
(function initFromQuery() {
  try {
    const params = new URLSearchParams(window.location.search);
    const view = params.get("view");
    const mode = params.get("mode");
    const step = params.get("step");

    if (view === "inspector" || mode === "relayout" || mode === "chaos" || mode === "initial") {
      appState.viewMode = "inspector";
      if (mode === "relayout") {
        appState.scenarioId = "kyoto_relayout";
        appState.frameIndex = SCENARIOS.kyoto_relayout.events.length - 1;
      } else if (mode === "chaos") {
        appState.scenarioId = "chaos_suite";
        const cId = params.get("case");
        if (cId && SCENARIOS.chaos_suite.cases.some((c) => c.id === cId)) {
          appState.chaosCaseId = cId;
        }
        const c = getActiveChaosCase();
        appState.frameIndex = c.category === "stream" ? c.events.length - 1 : 0;
      }
    } else {
      appState.viewMode = "experience";
      if (step === "1" || step === "2" || step === "3") {
        initialExpStep = Number(step);
      }
    }
  } catch (_e) {
    // ignore invalid query
  }
})();

updateThemeUI();
updateViewModeUI();
updatePlayButton();
renderAll();
if (appState.viewMode === "experience" && initialExpStep > 0) {
  triggerExperienceStep(initialExpStep);
}
