/**
 * FolioZero Dual-Mode Showcase & AG-UI 1.0 × A2UI v1.0 Protocol Inspector
 * Default: Experience Mode (Integrated Titanium iPhone Darkroom + Privacy Receipt)
 * On-Demand: Protocol Inspector Mode (15-frame + 10-frame + dynamic 13 chaos cases)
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
import {
  applySliderScrubInput,
  clearRevealPreviewState,
  getDisplayedKelvin,
  resolveDraftAfterUndo,
} from "./view-state.js";
import {
  CANVAS_HEIGHT,
  CANVAS_WIDTH,
  PHYSICS_SCENES,
  compute16x16LuminanceStats,
  runInteractivePhysicsPass,
} from "./artboard-physics-engine.js";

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

const SCENE_ZH_MAP = Object.freeze({
  daylight: "日光建筑",
  golden_hour: "午后斜阳",
  night_scene: "雨夜暖光",
  indoor: "室内光影",
  portrait: "人像",
});

// Protocol canonical preset (-650K) used by Step 1 reveal and Inspector baseline
const PRESET_COOL_GRADE = Object.freeze({
  tempDeltaK: -650,
  contrast: 0.16,
  fade: 0.08,
  grain: 0.12,
});

const EXPERIENCE_GUARD_CASES = [
  "reject_host_chrome_hijack",
  "reject_raw_gps_coordinates",
  "reject_base64_image_smuggling",
  "reject_overwrite_locked_cover",
];

const SPEEDS = [1, 1.8, 0.6];

// Inline linear SVG icon library (zero emojis, zero external URLs)
const ICONS = Object.freeze({
  lock: `<svg width="11" height="11" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2.5"/><path d="M8 11V7.5a4 4 0 0 1 8 0V11"/></svg>`,
  unlock: `<svg width="11" height="11" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2.5"/><path d="M8 11V7.5a4 4 0 0 1 7.6-1.7"/></svg>`,
  check: `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M5 13l4.5 4.5L19 7"/></svg>`,
  close: `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><path d="M6 6l12 12M18 6L6 18"/></svg>`,
  sun: `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/></svg>`,
  moon: `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>`,
  play: `<svg width="11" height="11" viewBox="0 0 24 24" fill="currentColor"><polygon points="6,4 20,12 6,20"/></svg>`,
  pause: `<svg width="11" height="11" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/></svg>`,
});

const appState = {
  viewMode: "experience", // "experience" | "inspector" | "physics"
  scenarioId: "kyoto_initial",
  frameIndex: SCENARIOS.kyoto_initial.events.length - 1,
  chaosCaseId: SCENARIOS.chaos_suite.cases[0]?.id ?? "",
  playing: false,
  playTimer: null,
  speedIdx: 0,
  showBoundaries: false,
  payloadOpen: false,
  compareOriginal: false,

  // Experience mode state
  expRelayoutActive: false,
  expActiveStep: 0, // 0 | 1 | 2 | 3
  expCompletedSteps: new Set(),
  expGuardCaseId: null, // null | chaos case id
  expGuardCursor: 0,
  expAuditOpen: false,
  expZoomOpen: false,
  expEvidenceOpen: false,
  expHeroPulse: false,
  expSelectedSwatch: null, // null | { hex, idx }
  expFeedback: {
    tone: "neutral",
    text: "拖动左侧色温尺或点第 1 步开始；点击封面可展开暗房对比。",
  },

  // Focus & scroll restoration across views and drawers
  savedScrollY: { experience: 0, inspector: 0, physics: 0 },
  savedFocusEl: { experience: null, inspector: null, physics: null },
  drawerReturnFocus: null,

  // Mode 3 (P2.1): Artboard R1–R4 Physical Solver X-Ray Lab state
  physSceneId: "pet_golden",
  physPointerBox: { ...PHYSICS_SCENES.pet_golden.defaultTextBox },
  physInkHex: PHYSICS_SCENES.pet_golden.inkPresets[0].hex,
  physRequestedMask: "rect",
  physRequestedZoom: 1.0,
  physEnableR1: true,
  physEnableR2: true,
  physEnableR4: true,
  physAutoDemoActive: false,
  physAutoDemoRafId: null,

  // Local interactive darkroom state (starts at neutral 0K so Step 1 reveal is unmistakable)
  kelvinDraft: 0,
  revealPreviewKelvin: null, // transient animation preview only; never mutates kelvinDraft until commit
  coverLockedOverride: true,
  workingFrames: structuredClone(SCENARIOS.kyoto_initial.outboundPayload.frames),
  undoStack: [], // entries: { undoSnapshot, previousDraft, committedDraft }
  appliedCount: 0,
  lastComputeMs: 0,
  actionLog: [],

  // Animation & scrub coordination
  revealRafId: null,
  scrubRafId: null,
  pendingCompareExitSync: false,
  isScrubbing: false,
};

const el = {
  togglePhysicsBtn: document.getElementById("toggle-physics-btn"),
  physicsToggleLabel: document.getElementById("physics-toggle-label"),
  openPhysicsFromEvidence: document.getElementById("open-physics-from-evidence"),
  toggleViewBtn: document.getElementById("toggle-view-btn"),
  viewToggleLabel: document.getElementById("view-toggle-label"),
  themeToggleBtn: document.getElementById("theme-toggle-btn"),
  themeIcon: document.getElementById("theme-icon"),
  themeLabel: document.getElementById("theme-label"),

  // Experience Mode elements
  experienceView: document.getElementById("experience-view"),
  expZeroKbBtn: document.getElementById("exp-zero-kb-btn"),
  expZeroKbLabel: document.getElementById("exp-zero-kb-label"),
  expStyleBtn: document.getElementById("exp-style-btn"),
  expStyleLabel: document.getElementById("exp-style-label"),

  expPhoneFolio: document.getElementById("exp-phone-folio"),
  expHeroCard: document.getElementById("exp-hero-card"),
  expHeroTrigger: document.getElementById("exp-hero-trigger"),
  expHeroImg: document.getElementById("exp-hero-img"),
  expHeroHud: document.getElementById("exp-hero-hud"),
  expHeroKicker: document.getElementById("exp-hero-kicker"),
  expHeroTitle: document.getElementById("exp-hero-title"),
  expLockToggle: document.getElementById("exp-lock-toggle"),
  expLockIcon: document.getElementById("exp-lock-icon"),
  expLockText: document.getElementById("exp-lock-text"),

  expPaletteBar: document.getElementById("exp-palette-bar"),
  expPaletteReadout: document.getElementById("exp-palette-readout"),
  expPaletteDot: document.getElementById("exp-palette-dot"),
  expPaletteText: document.getElementById("exp-palette-text"),

  expSplitWrap: document.getElementById("exp-split-wrap"),
  expSplitGrid: document.getElementById("exp-split-grid"),
  expSplitImg0: document.getElementById("exp-split-img-0"),
  expSplitBadge0: document.getElementById("exp-split-badge-0"),
  expSplitImg1: document.getElementById("exp-split-img-1"),
  expSplitBadge1: document.getElementById("exp-split-badge-1"),

  expNightCard: document.getElementById("exp-night-card"),
  expNightImg: document.getElementById("exp-night-img"),
  expNightBadge: document.getElementById("exp-night-badge"),

  // In-Phone Darkroom Zoom
  expDarkroomZoom: document.getElementById("exp-darkroom-zoom"),
  expZoomTitle: document.getElementById("exp-zoom-title"),
  expZoomHint: document.getElementById("exp-zoom-hint"),
  expZoomClose: document.getElementById("exp-zoom-close"),
  expZoomStage: document.getElementById("exp-zoom-stage"),
  expZoomOrigImg: document.getElementById("exp-zoom-orig-img"),
  expZoomGradedLayer: document.getElementById("exp-zoom-graded-layer"),
  expZoomGradedImg: document.getElementById("exp-zoom-graded-img"),
  expZoomDivider: document.getElementById("exp-zoom-divider"),
  expZoomBadgeLeft: document.getElementById("exp-zoom-badge-left"),
  expZoomBadge: document.getElementById("exp-zoom-badge"),

  // Integrated Bottom Kelvin Vernier
  expBtnCompare: document.getElementById("exp-btn-compare"),
  expKelvinReadout: document.getElementById("exp-kelvin-readout"),
  expVernierNeedle: document.getElementById("exp-vernier-needle"),
  expKelvinSlider: document.getElementById("exp-kelvin-slider"),
  expBtnApply: document.getElementById("exp-btn-apply"),
  expBtnUndo: document.getElementById("exp-btn-undo"),

  // In-Phone Drawers
  expSheetBackdrop: document.getElementById("exp-sheet-backdrop"),
  expAuditDrawer: document.getElementById("exp-audit-drawer"),
  expGuardDrawer: document.getElementById("exp-guard-drawer"),

  // Right Guide & Receipt
  expGuidedSteps: document.getElementById("exp-guided-steps"),
  expFeedbackBar: document.getElementById("exp-feedback-bar"),
  expFeedbackText: document.getElementById("exp-feedback-text"),
  expReceiptKb: document.getElementById("exp-receipt-kb"),
  expReceiptCounts: document.getElementById("exp-receipt-counts"),
  expToggleEvidenceBtn: document.getElementById("exp-toggle-evidence-btn"),
  expToggleEvidenceLabel: document.getElementById("exp-toggle-evidence-label"),
  expOpenAuditDrawerBtn: document.getElementById("exp-open-audit-drawer-btn"),
  openInspectorFromEvidence: document.getElementById("open-inspector-from-evidence"),
  expInspectorEntryLabel: document.getElementById("exp-inspector-entry-label"),
  expEvidenceDrawer: document.getElementById("exp-evidence-drawer"),
  expEvidenceList: document.getElementById("exp-evidence-list"),
  expEvidenceFootnote: document.getElementById("exp-evidence-footnote"),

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
  chaosPanelTitle: document.getElementById("chaos-panel-title"),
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

  // Physics X-Ray Lab elements
  physicsView: document.getElementById("physics-view"),
  physSceneSwitcher: document.getElementById("phys-scene-switcher"),
  physAutoDemoBtn: document.getElementById("phys-auto-demo-btn"),
  physDemoIcon: document.getElementById("phys-demo-icon"),
  physDemoLabel: document.getElementById("phys-demo-label"),
  physSnapFaceBtn: document.getElementById("phys-snap-face-btn"),
  physSnapSafeBtn: document.getElementById("phys-snap-safe-btn"),
  physBackExpBtn: document.getElementById("phys-back-exp-btn"),
  physSchemaPill: document.getElementById("phys-schema-pill"),
  physFpsPill: document.getElementById("phys-fps-pill"),
  physCanvasFrame: document.getElementById("phys-canvas-frame"),
  physPhotoMaskWrap: document.getElementById("phys-photo-mask-wrap"),
  physPhotoImg: document.getElementById("phys-photo-img"),
  physZonesLayer: document.getElementById("phys-zones-layer"),
  physGhostBox: document.getElementById("phys-ghost-box"),
  physVectorLine: document.getElementById("phys-vector-line"),
  physHeadlineNode: document.getElementById("phys-headline-node"),
  physHeadlineChip: document.getElementById("phys-headline-chip"),
  physHeadlinePlate: document.getElementById("phys-headline-plate"),
  physHeadlineText: document.getElementById("phys-headline-text"),
  physSublineText: document.getElementById("phys-subline-text"),
  physLiveBanner: document.getElementById("phys-live-banner"),
  physRuleToggles: document.getElementById("phys-rule-toggles"),
  physInkPresets: document.getElementById("phys-ink-presets"),
  physMaskPresets: document.getElementById("phys-mask-presets"),
  physR1Card: document.getElementById("phys-r1-card"),
  physR1Badge: document.getElementById("phys-r1-badge"),
  physR1Coverage: document.getElementById("phys-r1-coverage"),
  physR1Detail: document.getElementById("phys-r1-detail"),
  physR2Card: document.getElementById("phys-r2-card"),
  physR2Badge: document.getElementById("phys-r2-badge"),
  physR2Vector: document.getElementById("phys-r2-vector"),
  physR2Detail: document.getElementById("phys-r2-detail"),
  physR4Card: document.getElementById("phys-r4-card"),
  physR4Badge: document.getElementById("phys-r4-badge"),
  physLoupeCanvas: document.getElementById("phys-loupe-canvas"),
  physR4Lum: document.getElementById("phys-r4-lum"),
  physR4Contrast: document.getElementById("phys-r4-contrast"),
  physR4Oklch: document.getElementById("phys-r4-oklch"),
  physR4SwatchReadout: document.getElementById("phys-r4-swatch-readout"),
  physR4Detail: document.getElementById("phys-r4-detail"),
  physWireBytesPill: document.getElementById("phys-wire-bytes-pill"),
  physCopyWireBtn: document.getElementById("phys-copy-wire-btn"),
  physWireJson: document.getElementById("phys-wire-json"),
};

function prefersReducedMotion() {
  return Boolean(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
}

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
  }, 2400);
}

/**
 * Deterministic Kelvin offset -> CSS filter preview.
 * 0K with neutral contrast returns subtle baseline; compareOriginal bypasses filter completely ("none").
 */
function gradeToCssFilter(grade, bypass = false) {
  if (bypass || !grade) return "none";
  const k = Number(grade.tempDeltaK ?? 0);
  const contrastVal = 1 + Number(grade.contrast ?? 0) * 0.45;
  if (k === 0) {
    return Math.abs(contrastVal - 1) < 0.005 ? "none" : `contrast(${contrastVal.toFixed(2)})`;
  }
  const ratio = Math.max(-1, Math.min(1, k / 1500));
  if (ratio < 0) {
    const amt = Math.abs(ratio);
    const hue = (-15 * amt).toFixed(1);
    const sat = (1 - 0.17 * amt).toFixed(2);
    const bright = (1 - 0.04 * amt).toFixed(2);
    return `saturate(${sat}) contrast(${contrastVal.toFixed(2)}) hue-rotate(${hue}deg) brightness(${bright})`;
  }
  const sepia = (0.3 * ratio).toFixed(2);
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
const INITIAL_PALETTE = getByJsonPointer(CACHED_INITIAL_REPLAY.dataModel, "/palette") ?? [
  "#2D3236",
  "#5F85A6",
  "#9AA7B2",
  "#C9B99F",
  "#DECBB5",
];

function getChaosCounts() {
  const cases = SCENARIOS.chaos_suite.cases;
  return {
    total: cases.length,
    privacy: cases.filter((c) => c.category === "privacy").length,
    stream: cases.filter((c) => c.category === "stream").length,
    action: cases.filter((c) => c.category === "action").length,
  };
}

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

function buildDraftReferenceGrade(kelvin = appState.kelvinDraft) {
  const k = Math.round(Number(kelvin ?? 0));
  if (k === 0) {
    return clampGrade({ tempDeltaK: 0, contrast: 0, fade: 0, grain: 0 });
  }
  return clampGrade({
    ...PRESET_COOL_GRADE,
    tempDeltaK: k,
  });
}

function getLiveGradePlan(kelvin = appState.kelvinDraft) {
  const t0 = performance.now();
  const refGrade = buildDraftReferenceGrade(kelvin);
  const plan = computeGroupGradePlan(appState.workingFrames, DEFAULT_HERO_TOKEN, {
    referenceGrade: refGrade,
  });
  const dt = performance.now() - t0;
  appState.lastComputeMs = Math.max(0.04, dt);
  return plan;
}

function getAppliedFrameGrade(assetToken) {
  const frame = appState.workingFrames.find((f) => f.assetToken === assetToken);
  return frame?.manualGrade ?? null;
}

function getEffectiveFrameGrade(assetToken, livePlan) {
  if (assetToken === DEFAULT_HERO_TOKEN) {
    return livePlan.referenceGrade;
  }
  return getAppliedFrameGrade(assetToken);
}

function isSameSyncResult(plan) {
  return plan.targets.every((t) => {
    const current = getAppliedFrameGrade(t.assetToken);
    return current && Math.round(current.tempDeltaK) === Math.round(t.appliedGrade.tempDeltaK);
  });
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

function applyDaylightSync({ silentToast = false, previousDraft = null, committedDraft = appState.kelvinDraft } = {}) {
  const plan = getLiveGradePlan();
  if (isSameSyncResult(plan) && previousDraft === null) {
    // Avoid stacking duplicate empty undo snapshots
    return { plan, changed: false };
  }

  const { nextFrames, undoSnapshot } = applyGradePlanWithUndo(appState.workingFrames, plan);
  // Keep workingFrames target applied values independent from future slider drafts
  const dampingByToken = new Map(plan.targets.map((t) => [t.assetToken, t.dampingFactor]));
  appState.workingFrames = nextFrames.map((f) => {
    if (f.assetToken === DEFAULT_HERO_TOKEN) {
      return { ...f, manualGrade: { ...plan.referenceGrade } };
    }
    if (dampingByToken.has(f.assetToken)) {
      return { ...f, appliedDampingFactor: dampingByToken.get(f.assetToken) };
    }
    return f;
  });

  appState.undoStack.push({
    undoSnapshot,
    previousDraft,
    committedDraft,
  });
  appState.appliedCount = appState.undoStack.length;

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
  return { plan, changed: true };
}

function undoLastSync(silentToast = false) {
  const entry = appState.undoStack.pop();
  if (!entry) return false;
  const { undoSnapshot } = entry;
  appState.workingFrames = undoGradePlan(appState.workingFrames, undoSnapshot).map((f) => {
    if (!f.manualGrade && "appliedDampingFactor" in f) {
      const clone = { ...f };
      delete clone.appliedDampingFactor;
      return clone;
    }
    return f;
  });
  appState.appliedCount = appState.undoStack.length;

  const { nextDraft, restoredPreviousDraft } = resolveDraftAfterUndo(appState.kelvinDraft, entry);
  appState.kelvinDraft = nextDraft;

  const msg = restoredPreviousDraft
    ? `已撤销同步并恢复先前手调色温 ${formatKelvin(nextDraft)}`
    : "已撤销两张日景同步，保留封面手调";

  recordUserAction("undo_grade", { restoredSnapshotId: undoSnapshot.snapshotId });
  if (!silentToast) {
    showToast(msg);
  }
  appState.expFeedback = { tone: "neutral", text: msg };
  return true;
}

function cancelRevealAnimation({ syncVisuals = true } = {}) {
  const hadRaf = Boolean(appState.revealRafId);
  if (appState.revealRafId) {
    cancelAnimationFrame(appState.revealRafId);
    appState.revealRafId = null;
  }
  const hadPreview = clearRevealPreviewState(appState);
  el.expHeroImg?.classList.remove("is-scrubbing");
  if ((hadRaf || hadPreview) && syncVisuals && appState.viewMode === "experience") {
    updateExperienceScrubFrame();
  }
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
  el.playIcon.innerHTML = appState.playing ? ICONS.pause : ICONS.play;
  el.playLabel.textContent = appState.playing ? "暂停" : "播放";
}

function updateThemeUI() {
  const theme = document.documentElement.getAttribute("data-theme") || "dark";
  const isDark = theme === "dark";
  el.themeLabel.textContent = isDark ? "纸感浅色" : "暗房黑";
  el.themeIcon.innerHTML = isDark ? ICONS.sun : ICONS.moon;
}

function updateViewModeUI(animate = false) {
  const isInspector = appState.viewMode === "inspector";
  const isPhysics = appState.viewMode === "physics";
  const isExperience = !isInspector && !isPhysics;
  document.documentElement.setAttribute("data-view", appState.viewMode);
  el.experienceView.hidden = !isExperience;
  el.inspectorView.hidden = !isInspector;
  if (el.physicsView) {
    el.physicsView.hidden = !isPhysics;
  }
  el.toggleViewBtn.setAttribute("aria-pressed", String(isInspector));
  el.viewToggleLabel.innerHTML = isInspector
    ? `协议透视<span class="nav-pill-suffix">（已展开）</span>`
    : `协议透视<span class="nav-pill-suffix">（AG-UI / A2UI）</span>`;

  if (el.togglePhysicsBtn && el.physicsToggleLabel) {
    el.togglePhysicsBtn.setAttribute("aria-pressed", String(isPhysics));
    el.physicsToggleLabel.innerHTML = isPhysics
      ? `物理避让透视<span class="nav-pill-suffix">（已展开）</span>`
      : `物理避让透视<span class="nav-pill-suffix">（R1–R4）</span>`;
  }

  if (!isInspector) {
    stopPlayback();
    document.body.classList.remove("show-boundaries");
  } else {
    document.body.classList.toggle("show-boundaries", appState.showBoundaries);
  }

  if (!isPhysics) {
    stopPhysicsAutoDemo();
  }

  if (animate && !prefersReducedMotion()) {
    const target = isPhysics ? el.physicsView : isInspector ? el.inspectorView : el.experienceView;
    if (target) {
      target.classList.remove("view-entering");
      void target.offsetWidth;
      target.classList.add("view-entering");
    }
  }
}

function switchViewMode(nextMode, options = {}) {
  const prevMode = appState.viewMode;
  if (prevMode === nextMode && !options.scenarioId) return;

  // Save current view scroll and focus; clear transient gestures & playback
  appState.savedScrollY[prevMode] = window.scrollY;
  appState.savedFocusEl[prevMode] = document.activeElement instanceof HTMLElement ? document.activeElement : null;
  stopPlayback();
  stopPhysicsAutoDemo();
  cancelRevealAnimation();
  resetZoomGestures();

  appState.viewMode = nextMode;

  if (nextMode === "inspector") {
    // Entry scenario priority: explicit option -> active guard -> active relayout -> initial
    if (options.scenarioId) {
      appState.scenarioId = options.scenarioId;
      if (options.chaosCaseId) {
        appState.chaosCaseId = options.chaosCaseId;
      }
      const evts = getActiveEvents();
      appState.frameIndex = evts.length > 0 ? evts.length - 1 : 0;
    } else if (appState.expGuardCaseId) {
      appState.scenarioId = "chaos_suite";
      appState.chaosCaseId = appState.expGuardCaseId;
      const c = getActiveChaosCase();
      appState.frameIndex = c.category === "stream" ? c.events.length - 1 : 0;
    } else if (appState.expRelayoutActive) {
      appState.scenarioId = "kyoto_relayout";
      appState.frameIndex = SCENARIOS.kyoto_relayout.events.length - 1;
    } else {
      appState.scenarioId = "kyoto_initial";
      appState.frameIndex = SCENARIOS.kyoto_initial.events.length - 1;
    }
  }

  updateViewModeUI(true);
  renderAll();

  // Restore scroll position cleanly without forced smooth jump to top
  const targetY = appState.savedScrollY[nextMode] ?? 0;
  window.scrollTo({ top: targetY, behavior: "auto" });

  const restoreFocus = appState.savedFocusEl[nextMode];
  if (restoreFocus && document.contains(restoreFocus) && !restoreFocus.closest("[hidden]")) {
    restoreFocus.focus({ preventScroll: true });
  }
}

function isCoverLocked(heroProps) {
  if (appState.viewMode === "inspector" && appState.scenarioId === "kyoto_relayout") {
    return true;
  }
  if (appState.coverLockedOverride !== null) return appState.coverLockedOverride;
  return Boolean(heroProps?.locked);
}

/* ==========================================================================
   MODE 1: Experience Mode — Stable DOM Updates, Drawers & Darkroom Zoom
   ========================================================================== */

function evaluateExperienceGuardCase(caseId) {
  const c = SCENARIOS.chaos_suite.cases.find((item) => item.id === caseId);
  if (!c) return null;
  if (c.category === "privacy") {
    const audit = evaluatePrivacyPayload(c.payload);
    return {
      caseId: c.id,
      category: c.category,
      shortLabel: c.shortLabel,
      code: audit.code,
      title: audit.title,
      explanation: audit.explanation,
      badge: "隐私防火墙 · 已阻断未发送",
      safePill: "已阻断未发送 · 原画册无损",
    };
  }
  if (c.category === "action") {
    const res = evaluateUpstreamAction(c.action);
    return {
      caseId: c.id,
      category: c.category,
      shortLabel: c.shortLabel,
      code: res.code,
      title: res.title,
      explanation: res.explanation,
      badge: "上行门禁 · 已阻断未发送",
      safePill: "已阻断未发送 · 原画册无损",
    };
  }
  const replay = replaySessionToFrame(c.events, c.events.length - 1, CATALOG_SPEC);
  const v = replay.violations[0];
  return {
    caseId: c.id,
    category: c.category,
    shortLabel: c.shortLabel,
    code: v?.code ?? c.expectedError,
    title: v?.title ?? c.title,
    explanation: v?.explanation ?? c.subtitle,
    badge: "宿主原子回滚 · 已阻断未渲染",
    safePill: "已阻断未渲染 · 原画册无损",
  };
}

function closePhoneDrawers({ restoreFocus = true } = {}) {
  const wasOpen = appState.expAuditOpen || Boolean(appState.expGuardCaseId);
  appState.expAuditOpen = false;
  appState.expGuardCaseId = null;
  if (appState.expActiveStep === 3) {
    appState.expActiveStep = 0;
  }
  renderExperienceMode(getLiveGradePlan());
  if (wasOpen && restoreFocus && appState.drawerReturnFocus && document.contains(appState.drawerReturnFocus)) {
    appState.drawerReturnFocus.focus({ preventScroll: true });
    appState.drawerReturnFocus = null;
  }
}

function openAuditDrawer(triggerEl) {
  appState.drawerReturnFocus = triggerEl instanceof HTMLElement ? triggerEl : document.activeElement;
  appState.expGuardCaseId = null; // mutually exclusive with guard drawer
  appState.expAuditOpen = true;
  renderExperienceMode(getLiveGradePlan());
  const closeBtn = el.expAuditDrawer.querySelector(".phone-drawer-close");
  closeBtn?.focus({ preventScroll: true });
}

function openGuardDrawer(caseId, triggerEl) {
  if (!appState.expGuardCaseId) {
    appState.drawerReturnFocus = triggerEl instanceof HTMLElement ? triggerEl : document.activeElement;
  }
  appState.expAuditOpen = false; // mutually exclusive with audit drawer
  appState.expGuardCaseId = caseId;
  renderExperienceMode(getLiveGradePlan());
  const closeBtn = el.expGuardDrawer.querySelector(".phone-drawer-close");
  closeBtn?.focus({ preventScroll: true });
}

function initPaletteBar() {
  el.expPaletteBar.innerHTML = INITIAL_PALETTE.slice(0, 5)
    .map(
      (hex, idx) => `
      <button
        type="button"
        class="palette-seg"
        data-hex="${escapeHtml(hex)}"
        data-idx="${idx}"
        style="background: ${escapeHtml(hex)};"
        aria-label="主色调 ${idx + 1}：${escapeHtml(hex)}"
        title="${escapeHtml(hex)}"
      ></button>`,
    )
    .join("");

  const selectHex = (btn) => {
    const hex = btn.getAttribute("data-hex");
    const idx = Number(btn.getAttribute("data-idx"));
    appState.expSelectedSwatch = { hex, idx };
    updatePaletteReadout();
  };

  el.expPaletteBar.addEventListener("pointerenter", (e) => {
    const seg = e.target.closest(".palette-seg");
    if (seg) selectHex(seg);
  }, true);

  el.expPaletteBar.addEventListener("focusin", (e) => {
    const seg = e.target.closest(".palette-seg");
    if (seg) selectHex(seg);
  });

  el.expPaletteBar.addEventListener("click", (e) => {
    const seg = e.target.closest(".palette-seg");
    if (!seg) return;
    selectHex(seg);
  });

  el.expPaletteReadout.addEventListener("click", async () => {
    const hex = appState.expSelectedSwatch?.hex ?? INITIAL_PALETTE[3];
    try {
      await navigator.clipboard.writeText(hex);
      showToast(`已复制色号 ${hex}`);
    } catch {
      showToast(`当前主色 ${hex}`);
    }
  });
}

function updatePaletteReadout() {
  const segs = el.expPaletteBar.querySelectorAll(".palette-seg");
  segs.forEach((seg) => {
    const idx = Number(seg.getAttribute("data-idx"));
    seg.classList.toggle("active", appState.expSelectedSwatch?.idx === idx);
  });

  if (appState.expSelectedSwatch) {
    el.expPaletteDot.style.background = appState.expSelectedSwatch.hex;
    el.expPaletteText.textContent = appState.expSelectedSwatch.hex;
  } else {
    el.expPaletteDot.style.background = INITIAL_PALETTE[3] ?? "#C9B99F";
    el.expPaletteText.textContent = "5 色提取";
  }
}

function renderAuditDrawerHtml() {
  const kbLabel = formatKb(BASE_PRIVACY_AUDIT.payloadBytes);
  const sampleHero = getSampleMeta(DEFAULT_HERO_TOKEN);
  const heroFrame = SCENARIOS.kyoto_initial.outboundPayload.frames.find(
    (f) => f.assetToken === DEFAULT_HERO_TOKEN,
  );
  const sampleExcerpt = {
    assetToken: heroFrame.assetToken,
    sceneCategory: heroFrame.sceneCategory,
    capturedTimeBucket: heroFrame.capturedTimeBucket,
    dominantPalette: heroFrame.dominantPalette.slice(0, 3),
    relativeStopLabel: heroFrame.relativeStopLabel,
  };

  return `
    <div class="phone-drawer-head">
      <div class="phone-drawer-title-group">
        <span class="phone-drawer-kicker">本地演示 · 拟发送的内容</span>
        <h3 class="phone-drawer-title" id="exp-audit-drawer-title">隐私审计凭条（0 原图上传）</h3>
      </div>
      <button type="button" class="phone-drawer-close" aria-label="关闭隐私审计抽屉">${ICONS.close}</button>
    </div>
    <div class="phone-drawer-body">
      <div class="drawer-stat-grid">
        <div class="drawer-stat">
          <span class="drawer-stat-label">原始照片像素</span>
          <span class="drawer-stat-val ok mono">0 B</span>
        </div>
        <div class="drawer-stat">
          <span class="drawer-stat-label">精确 GPS 坐标</span>
          <span class="drawer-stat-val ok mono">0 条</span>
        </div>
        <div class="drawer-stat">
          <span class="drawer-stat-label">拟发语义摘要</span>
          <span class="drawer-stat-val mono">${BASE_PRIVACY_AUDIT.frameCount} 份 · ${kbLabel}</span>
        </div>
        <div class="drawer-stat">
          <span class="drawer-stat-label">入册 / 端侧折叠</span>
          <span class="drawer-stat-val mono">${BASE_PRIVACY_AUDIT.eligibleCount} 入册 / ${BASE_PRIVACY_AUDIT.culledCount} 折叠</span>
        </div>
      </div>

      <div class="drawer-mapping-card">
        <div class="drawer-mapping-head">
          <img class="drawer-mapping-thumb" src="${sampleHero.src}" alt="${escapeHtml(sampleHero.title)}" />
          <div>
            <div class="drawer-mapping-label">样例映射：${escapeHtml(sampleHero.title)}</div>
            <div class="drawer-mapping-sub">原图留在本机相册，仅拟发下方脱敏字段</div>
          </div>
        </div>
        <pre class="drawer-mini-json">${highlightJson(sampleExcerpt)}</pre>
      </div>

      <p class="drawer-note">
        当前色温预览（<strong class="mono">${formatKelvin(appState.kelvinDraft)}</strong>）仅在本机实时计算，不随摘要上传；本页为静态演示样例，不发起真实网络抓包或上传。
      </p>

      <div class="phone-drawer-actions">
        <button type="button" class="phone-drawer-btn primary" data-audit-action="close">返回画册</button>
        <button type="button" class="phone-drawer-btn" data-audit-action="inspector">查看完整 JSON 载荷</button>
      </div>
    </div>
  `;
}

function renderGuardDrawerHtml(guardResult) {
  return `
    <div class="phone-drawer-head">
      <div class="phone-drawer-title-group">
        <span class="phone-drawer-kicker">${escapeHtml(guardResult.badge)}</span>
        <h3 class="phone-drawer-title" id="exp-guard-drawer-title">${escapeHtml(guardResult.title)}</h3>
      </div>
      <button type="button" class="phone-drawer-close" aria-label="关闭拦截抽屉">${ICONS.close}</button>
    </div>
    <div class="phone-drawer-body">
      <div class="guard-status-row">
        <span class="guard-pill guard-pill-danger">模拟违规输入</span>
        <span class="guard-pill guard-pill-safe">${escapeHtml(guardResult.safePill)}</span>
      </div>
      <div class="guard-code-box">${escapeHtml(guardResult.code)}</div>
      <p class="guard-desc">${escapeHtml(guardResult.explanation)}</p>
      <p class="drawer-note">
        您当前的封面锁定、色温手调（<strong class="mono">${formatKelvin(appState.kelvinDraft)}</strong>）与撤销历史均保持原样，未被违规响应污染。
      </p>
      <div class="phone-drawer-actions">
        <button type="button" class="phone-drawer-btn primary" data-guard-action="dismiss">继续浏览</button>
        <button type="button" class="phone-drawer-btn" data-guard-action="next">换一种拦截</button>
        <button type="button" class="phone-drawer-btn" data-guard-action="inspector">看协议帧</button>
      </div>
    </div>
  `;
}

function renderExperienceMode(livePlan) {
  const kbLabel = formatKb(BASE_PRIVACY_AUDIT.payloadBytes);
  const chaosCounts = getChaosCounts();

  el.expReceiptKb.textContent = kbLabel;
  el.expReceiptCounts.innerHTML = `<span class="nowrap">${BASE_PRIVACY_AUDIT.frameCount} 份</span>摘要（<span class="nowrap">${BASE_PRIVACY_AUDIT.eligibleCount} 入册</span> / <span class="nowrap">${BASE_PRIVACY_AUDIT.culledCount} 折叠</span>）`;
  el.expInspectorEntryLabel.textContent = `协议透视 · ${chaosCounts.total} 项反例`;
  el.expEvidenceFootnote.textContent = `另有 ${BASE_PRIVACY_AUDIT.culledCount} 张连拍重复或模糊废片已在端侧自动折叠，未进入画册；共 ${BASE_PRIVACY_AUDIT.frameCount} 份脱敏摘要（${kbLabel}）。`;

  const isMinimal = appState.expRelayoutActive;
  const guardResult = appState.expGuardCaseId
    ? evaluateExperienceGuardCase(appState.expGuardCaseId)
    : null;

  // Phone topbar controls
  el.expZeroKbBtn.classList.toggle("guard-active", Boolean(guardResult));
  el.expZeroKbBtn.setAttribute("aria-expanded", String(appState.expAuditOpen));
  el.expZeroKbLabel.textContent = guardResult ? "越权已拦截 · 0 损坏" : "0 KB 原图上传";

  el.expStyleBtn.setAttribute("aria-pressed", String(isMinimal));
  el.expStyleLabel.textContent = isMinimal ? "极简留白" : "经典杂志";

  // Folio body layout classes (never rebuild DOM nodes, preserve CSS transitions!)
  el.expPhoneFolio.classList.toggle("density-minimal", isMinimal);
  el.expPhoneFolio.classList.toggle("dimmed", Boolean(guardResult || appState.expAuditOpen));
  el.expHeroCard.classList.toggle("highlight-pulse", appState.expHeroPulse);

  // Hero photo & controls
  const heroLocked = Boolean(appState.coverLockedOverride);
  const shownKelvin = getDisplayedKelvin(appState);
  const shownGrade = buildDraftReferenceGrade(shownKelvin);
  const heroFilter = gradeToCssFilter(shownGrade, appState.compareOriginal);
  el.expHeroImg.style.filter = heroFilter;
  el.expHeroHud.textContent = appState.compareOriginal
    ? "原图对照"
    : `${formatKelvin(shownKelvin)} · 35mm`;
  el.expLockToggle.classList.toggle("locked", heroLocked);
  el.expLockToggle.setAttribute("aria-pressed", String(heroLocked));
  el.expLockIcon.innerHTML = heroLocked ? ICONS.lock : ICONS.unlock;
  el.expLockText.textContent = heroLocked ? "已锁封面" : "锁封面";

  // Palette strip active state
  updatePaletteReadout();

  // Split spread — read ACTUAL applied grades from workingFrames (never livePlan draft!)
  el.expSplitWrap.classList.toggle("minimal-framed", isMinimal);
  el.expSplitGrid.classList.toggle("minimal", isMinimal);
  syncExperienceSplitSpread();

  // Night lantern card (always filter: none, highlights amber rim when daylight sync applied)
  const hasSyncedDaylight = Boolean(
    getAppliedFrameGrade(MUSEUM_TOKEN) || getAppliedFrameGrade(CAFE_TOKEN),
  );
  el.expNightImg.style.filter = "none";
  el.expNightCard.classList.toggle("protected", hasSyncedDaylight);
  el.expNightBadge.textContent = hasSyncedDaylight ? "保留原色" : "夜景自动豁免";

  // Integrated bottom Kelvin vernier
  syncVernierVisuals();
  el.expBtnApply.textContent = `同步日景 (${livePlan.targets.length} 张)`;
  const canUndo = appState.undoStack.length > 0;
  el.expBtnUndo.disabled = !canUndo;
  el.expBtnUndo.textContent = canUndo ? `撤销 (${appState.undoStack.length})` : "撤销";

  // In-Phone Darkroom Zoom overlay state
  el.expDarkroomZoom.hidden = !appState.expZoomOpen;
  if (appState.expZoomOpen) {
    syncZoomVisuals();
  }

  // In-Phone Mutually Exclusive Drawers
  const anyDrawer = appState.expAuditOpen || Boolean(guardResult);
  el.expSheetBackdrop.hidden = !anyDrawer;

  if (appState.expAuditOpen) {
    el.expAuditDrawer.hidden = false;
    el.expAuditDrawer.innerHTML = renderAuditDrawerHtml();
    el.expAuditDrawer.querySelector(".phone-drawer-close")?.addEventListener("click", () => {
      closePhoneDrawers({ restoreFocus: true });
    });
    el.expAuditDrawer.querySelector('[data-audit-action="close"]')?.addEventListener("click", () => {
      closePhoneDrawers({ restoreFocus: true });
    });
    el.expAuditDrawer.querySelector('[data-audit-action="inspector"]')?.addEventListener("click", () => {
      appState.payloadOpen = true;
      el.privacyPayloadDrawer.hidden = false;
      el.togglePayloadBtn.setAttribute("aria-expanded", "true");
      el.togglePayloadBtn.textContent = "收起外发载荷";
      appState.expAuditOpen = false;
      switchViewMode("inspector", { scenarioId: "kyoto_initial" });
    });
  } else {
    el.expAuditDrawer.hidden = true;
  }

  if (guardResult) {
    el.expGuardDrawer.hidden = false;
    el.expGuardDrawer.innerHTML = renderGuardDrawerHtml(guardResult);
    el.expGuardDrawer.querySelector(".phone-drawer-close")?.addEventListener("click", () => {
      closePhoneDrawers({ restoreFocus: true });
    });
    el.expGuardDrawer.querySelector('[data-guard-action="dismiss"]')?.addEventListener("click", () => {
      closePhoneDrawers({ restoreFocus: true });
    });
    el.expGuardDrawer.querySelector('[data-guard-action="next"]')?.addEventListener("click", () => {
      triggerExperienceStep(3);
    });
    el.expGuardDrawer.querySelector('[data-guard-action="inspector"]')?.addEventListener("click", () => {
      const targetCase = appState.expGuardCaseId;
      switchViewMode("inspector", { scenarioId: "chaos_suite", chaosCaseId: targetCase });
    });
  } else {
    el.expGuardDrawer.hidden = true;
  }

  // Right column 3-Step cards & shared feedback strip
  renderExperienceGuideCards();

  // Collapsible Evidence Detail Panel
  el.expToggleEvidenceBtn.setAttribute("aria-expanded", String(appState.expEvidenceOpen));
  el.expToggleEvidenceLabel.textContent = appState.expEvidenceOpen ? "收起明细" : "查看明细";
  el.expEvidenceDrawer.hidden = !appState.expEvidenceOpen;
  if (appState.expEvidenceOpen) {
    renderExperienceEvidenceList(livePlan);
  }
}

function syncExperienceSplitSpread() {
  const museumFrame = appState.workingFrames.find((f) => f.assetToken === MUSEUM_TOKEN);
  const cafeFrame = appState.workingFrames.find((f) => f.assetToken === CAFE_TOKEN);
  const museumApplied = museumFrame?.manualGrade ?? null;
  const cafeApplied = cafeFrame?.manualGrade ?? null;

  el.expSplitImg0.style.filter = gradeToCssFilter(museumApplied, appState.compareOriginal);
  if (museumApplied && !appState.compareOriginal) {
    el.expSplitBadge0.hidden = false;
    el.expSplitBadge0.textContent = formatKelvin(museumApplied.tempDeltaK);
  } else {
    el.expSplitBadge0.hidden = true;
  }

  el.expSplitImg1.style.filter = gradeToCssFilter(cafeApplied, appState.compareOriginal);
  if (cafeApplied && !appState.compareOriginal) {
    const damp = cafeFrame?.appliedDampingFactor;
    el.expSplitBadge1.hidden = false;
    el.expSplitBadge1.textContent = damp && damp < 1
      ? `${formatKelvin(cafeApplied.tempDeltaK)} ×${damp}`
      : formatKelvin(cafeApplied.tempDeltaK);
  } else {
    el.expSplitBadge1.hidden = true;
  }
}

function syncVernierVisuals() {
  const k = getDisplayedKelvin(appState);
  const pct = ((k + 1500) / 3000) * 100;
  const toneClass = k > 0 ? "warm" : k < 0 ? "cool" : "neutral";

  el.expKelvinSlider.value = String(k);
  el.expVernierNeedle.style.left = `${pct}%`;
  el.expVernierNeedle.className = `vernier-needle ${toneClass}`;
  el.expKelvinReadout.textContent = appState.compareOriginal ? "原图" : formatKelvin(k);
  el.expKelvinReadout.className = `dock-kelvin mono ${appState.compareOriginal ? "neutral" : toneClass}`;
  el.expBtnCompare.setAttribute("aria-pressed", String(appState.compareOriginal));
  el.expBtnCompare.textContent = appState.compareOriginal ? "看调色" : "对比";
}

function updateExperienceScrubFrame({ restoreCompareDependents = false } = {}) {
  const shownKelvin = getDisplayedKelvin(appState);
  const refGrade = buildDraftReferenceGrade(shownKelvin);
  const filterCss = gradeToCssFilter(refGrade, appState.compareOriginal);

  syncVernierVisuals();
  el.expHeroImg.style.filter = filterCss;
  el.expHeroHud.textContent = appState.compareOriginal
    ? "原图对照"
    : `${formatKelvin(shownKelvin)} · 35mm`;

  if (restoreCompareDependents) {
    syncExperienceSplitSpread();
    if (appState.expEvidenceOpen) {
      renderExperienceEvidenceList(getLiveGradePlan(shownKelvin));
    }
  } else {
    // Update only hero thumbnail in expanded evidence drawer without rebuilding DOM list
    const heroEvImg = el.expEvidenceList.querySelector('[data-ev-img="hero"]');
    if (heroEvImg) {
      heroEvImg.style.filter = filterCss;
    }
    const heroEvStatus = el.expEvidenceList.querySelector('[data-ev-status="hero"]');
    if (heroEvStatus) {
      heroEvStatus.textContent = `${appState.coverLockedOverride ? "封面已锁" : "封面主图"} · ${formatKelvin(shownKelvin)}`;
    }
  }

  if (appState.expZoomOpen) {
    syncZoomVisuals();
  }
}

function renderExperienceGuideCards() {
  const cards = el.expGuidedSteps.querySelectorAll(".guide-card");
  cards.forEach((card) => {
    const num = Number(card.getAttribute("data-exp-step"));
    const isActive = appState.expActiveStep === num;
    const isCompleted = appState.expCompletedSteps.has(num);
    card.classList.toggle("active", isActive);
    card.classList.toggle("completed", isCompleted);

    const badge = document.getElementById(`exp-step-num-${num}`);
    if (badge) {
      badge.innerHTML = isCompleted && !isActive ? ICONS.check : String(num);
    }
  });

  el.expFeedbackBar.className = `guided-feedback-bar tone-${appState.expFeedback.tone}`;
  el.expFeedbackText.textContent = appState.expFeedback.text;
}

function renderExperienceEvidenceList(livePlan) {
  el.expEvidenceList.innerHTML = ORDERED_SAMPLE_TOKENS.map((tok) => {
    const sample = getSampleMeta(tok);
    const frame = appState.workingFrames.find((f) => f.assetToken === tok);
    const primaryHex = frame?.dominantPalette?.[2] ?? frame?.dominantPalette?.[0] ?? "#888888";
    const sceneZh = SCENE_ZH_MAP[frame?.sceneCategory] ?? "日光场景";
    const isHero = tok === DEFAULT_HERO_TOKEN;
    const isNight = tok === NIGHT_TOKEN;
    const appliedGrade = isHero ? livePlan.referenceGrade : getAppliedFrameGrade(tok);

    let statusText = "";
    let pillTone = "";
    if (isHero) {
      statusText = `${appState.coverLockedOverride ? "封面已锁" : "封面主图"} · ${formatKelvin(appState.kelvinDraft)}`;
      pillTone = appState.kelvinDraft !== 0 ? "accent-sky" : "";
    } else if (isNight) {
      const hasSynced = Boolean(getAppliedFrameGrade(MUSEUM_TOKEN) || getAppliedFrameGrade(CAFE_TOKEN));
      statusText = hasSynced ? "夜景保护 · 原色保留" : "夜景自动豁免";
      pillTone = "accent-amber";
    } else if (appliedGrade) {
      const damp = frame?.appliedDampingFactor;
      statusText = damp && damp < 1
        ? `已同步 ${formatKelvin(appliedGrade.tempDeltaK)} ×${damp}`
        : `已同步 ${formatKelvin(appliedGrade.tempDeltaK)}`;
      pillTone = "accent-sky";
    } else {
      statusText = frame?.sceneCategory === "golden_hour" ? "待同步（跨光影 ×0.85）" : "待同步";
    }

    const thumbFilter = isNight ? "none" : gradeToCssFilter(appliedGrade, appState.compareOriginal);

    return `
      <div class="evidence-row ${isNight ? "night-row" : ""}">
        <div class="evidence-thumb">
          <img
            src="${sample.src}"
            alt="${escapeHtml(sample.title)}"
            ${isHero ? 'data-ev-img="hero"' : ""}
            style="filter: ${thumbFilter};"
          />
        </div>
        <div class="evidence-copy">
          <span class="evidence-name">${escapeHtml(sample.title)}</span>
          <span class="evidence-scene">${escapeHtml(sceneZh)} · ${escapeHtml(frame?.capturedTimeBucket ?? "")}</span>
        </div>
        <span class="evidence-summary-pill ${pillTone}">
          <span class="evidence-dot" style="background: ${escapeHtml(primaryHex)};"></span>
          <span ${isHero ? 'data-ev-status="hero"' : ""}>${escapeHtml(statusText)}</span>
        </span>
      </div>
    `;
  }).join("");
}

function triggerExperienceStep(stepNum, triggerEl = null) {
  cancelRevealAnimation();

  if (stepNum === 1) {
    appState.expAuditOpen = false;
    appState.expGuardCaseId = null;
    appState.compareOriginal = false;
    appState.expActiveStep = 1;
    appState.expHeroPulse = false;

    const startK = appState.kelvinDraft;
    const targetK = PRESET_COOL_GRADE.tempDeltaK; // -650K
    const hadCustomDraft = startK !== 0 && startK !== targetK;
    const previousDraftForUndo = hadCustomDraft ? startK : null;

    const finalizeSync = () => {
      appState.revealPreviewKelvin = null;
      appState.kelvinDraft = targetK;
      el.expHeroImg.classList.remove("is-scrubbing");
      const { plan } = applyDaylightSync({
        silentToast: true,
        previousDraft: previousDraftForUndo,
        committedDraft: targetK,
      });
      appState.expCompletedSteps.add(1);

      const museumApplied = getAppliedFrameGrade(MUSEUM_TOKEN);
      const cafeApplied = getAppliedFrameGrade(CAFE_TOKEN);
      appState.expFeedback = {
        tone: "sky",
        text: hadCustomDraft
          ? `已试用 -650K 预设并同步 2 张日景（庭院 ${formatKelvin(museumApplied?.tempDeltaK ?? -650)} · 咖啡馆 ${formatKelvin(cafeApplied?.tempDeltaK ?? -553)}），雨夜保留原色，可点撤销回到 ${formatKelvin(startK)}。`
          : `已同步 ${plan.targets.length} 张日景（庭院 ${formatKelvin(museumApplied?.tempDeltaK ?? -650)} · 咖啡馆 ${formatKelvin(cafeApplied?.tempDeltaK ?? -553)}），雨夜灯笼原色保留。`,
      };
      renderExperienceMode(getLiveGradePlan());
    };

    if (prefersReducedMotion()) {
      finalizeSync();
      return;
    }

    // 380ms reveal sweep — writes ONLY transient revealPreviewKelvin; commits kelvinDraft on finish
    const sweepFrom = startK === targetK ? 0 : startK;
    const duration = 380;
    const t0 = performance.now();
    el.expHeroImg.classList.add("is-scrubbing");

    const tick = (now) => {
      const raw = Math.min(1, (now - t0) / duration);
      const eased = 1 - Math.pow(1 - raw, 3);
      appState.revealPreviewKelvin = Math.round((sweepFrom + (targetK - sweepFrom) * eased) / 25) * 25;
      updateExperienceScrubFrame();
      if (raw < 1) {
        appState.revealRafId = requestAnimationFrame(tick);
      } else {
        appState.revealRafId = null;
        finalizeSync();
      }
    };
    appState.revealRafId = requestAnimationFrame(tick);
    return;
  }

  if (stepNum === 2) {
    appState.expAuditOpen = false;
    appState.expGuardCaseId = null;
    appState.compareOriginal = false;
    appState.coverLockedOverride = true;
    appState.expRelayoutActive = !appState.expRelayoutActive;
    appState.expActiveStep = 2;
    appState.expCompletedSteps.add(2);
    appState.expHeroPulse = true;

    const styleName = appState.expRelayoutActive ? "极简留白" : "经典杂志";
    recordUserAction("relayout_narrative", {
      targetStyle: appState.expRelayoutActive ? "minimal_whitespace" : "editorial_classic",
      preserveLockedCover: true,
      preservedKelvin: appState.kelvinDraft,
    });

    appState.expFeedback = {
      tone: "amber",
      text: `已原地切换为「${styleName}」，封面保持锁定，当前色温 ${formatKelvin(appState.kelvinDraft)} 原样保留。`,
    };
    renderExperienceMode(getLiveGradePlan());

    setTimeout(() => {
      appState.expHeroPulse = false;
      el.expHeroCard.classList.remove("highlight-pulse");
    }, 760);
    return;
  }

  if (stepNum === 3) {
    const caseId = EXPERIENCE_GUARD_CASES[appState.expGuardCursor % EXPERIENCE_GUARD_CASES.length];
    appState.expGuardCursor += 1;
    appState.expActiveStep = 3;
    appState.expCompletedSteps.add(3);
    appState.expHeroPulse = false;

    const res = evaluateExperienceGuardCase(caseId);
    appState.expFeedback = {
      tone: "danger",
      text: `已阻断「${res?.shortLabel ?? "越权输入"}」（${res?.code ?? "BLOCKED"}），原画册与 ${formatKelvin(appState.kelvinDraft)} 手调零损坏。`,
    };
    openGuardDrawer(caseId, triggerEl);
  }
}

/* ==========================================================================
   In-Phone Darkroom Zoom: Hold 240ms for Original + Horizontal Wipe Compare
   ========================================================================== */
const zoomGesture = {
  pointerId: null,
  startX: 0,
  startY: 0,
  holdTimer: null,
  holdingOrig: false,
  wiping: false,
  wipePct: 50,
  suppressNextClick: false,
};

function resetZoomGestures() {
  clearTimeout(zoomGesture.holdTimer);
  zoomGesture.holdTimer = null;
  zoomGesture.pointerId = null;
  zoomGesture.holdingOrig = false;
  zoomGesture.wiping = false;
  zoomGesture.suppressNextClick = false;
  if (el.expZoomStage) {
    syncZoomVisuals();
  }
}

function syncZoomVisuals() {
  const shownKelvin = getDisplayedKelvin(appState);
  const refGrade = buildDraftReferenceGrade(shownKelvin);
  const filterCss = gradeToCssFilter(refGrade, false);
  el.expZoomOrigImg.style.filter = "none";
  el.expZoomGradedImg.style.filter = filterCss;

  if (zoomGesture.wiping) {
    const pct = Math.max(4, Math.min(96, zoomGesture.wipePct));
    el.expZoomGradedLayer.style.clipPath = `inset(0 0 0 ${pct}%)`;
    el.expZoomDivider.hidden = false;
    el.expZoomDivider.style.left = `${pct}%`;
    el.expZoomBadgeLeft.hidden = false;
    el.expZoomBadge.textContent = formatKelvin(shownKelvin);
  } else if (zoomGesture.holdingOrig || appState.compareOriginal) {
    el.expZoomGradedLayer.style.clipPath = "inset(0 0 0 100%)";
    el.expZoomDivider.hidden = true;
    el.expZoomBadgeLeft.hidden = true;
    el.expZoomBadge.textContent = "原图对照";
  } else {
    el.expZoomGradedLayer.style.clipPath = "inset(0 0 0 0)";
    el.expZoomDivider.hidden = true;
    el.expZoomBadgeLeft.hidden = true;
    el.expZoomBadge.textContent = shownKelvin === 0
      ? "0K 无偏移"
      : `${formatKelvin(shownKelvin)} · 调色预览`;
  }
}

function openDarkroomZoom() {
  appState.expAuditOpen = false;
  appState.expGuardCaseId = null;
  appState.expZoomOpen = true;
  resetZoomGestures();
  renderExperienceMode(getLiveGradePlan());
  el.expZoomClose.focus({ preventScroll: true });
}

function closeDarkroomZoom() {
  if (!appState.expZoomOpen) return;
  appState.expZoomOpen = false;
  resetZoomGestures();
  renderExperienceMode(getLiveGradePlan());
  el.expHeroTrigger.focus({ preventScroll: true });
}

function initZoomStageGestures() {
  const stage = el.expZoomStage;

  const endPointer = () => {
    clearTimeout(zoomGesture.holdTimer);
    zoomGesture.holdTimer = null;
    if (zoomGesture.holdingOrig || zoomGesture.wiping) {
      zoomGesture.suppressNextClick = true;
    }
    zoomGesture.pointerId = null;
    zoomGesture.holdingOrig = false;
    zoomGesture.wiping = false;
    syncZoomVisuals();
  };

  stage.addEventListener("pointerdown", (e) => {
    if (e.button !== 0 && e.pointerType === "mouse") return;
    zoomGesture.pointerId = e.pointerId;
    zoomGesture.startX = e.clientX;
    zoomGesture.startY = e.clientY;
    zoomGesture.holdingOrig = false;
    zoomGesture.wiping = false;
    zoomGesture.suppressNextClick = false;

    try {
      stage.setPointerCapture(e.pointerId);
    } catch {
      // ignore capture failure on synthetic events
    }

    clearTimeout(zoomGesture.holdTimer);
    zoomGesture.holdTimer = setTimeout(() => {
      if (zoomGesture.pointerId === e.pointerId && !zoomGesture.wiping) {
        zoomGesture.holdingOrig = true;
        syncZoomVisuals();
      }
    }, 240);
  });

  stage.addEventListener("pointermove", (e) => {
    if (zoomGesture.pointerId !== e.pointerId) return;
    const dx = e.clientX - zoomGesture.startX;
    const dy = e.clientY - zoomGesture.startY;

    if (!zoomGesture.wiping) {
      // Yield to vertical scroll when vertical gesture dominates
      if (Math.abs(dy) > 10 && Math.abs(dy) > Math.abs(dx)) {
        endPointer();
        return;
      }
      if (Math.abs(dx) > 8) {
        clearTimeout(zoomGesture.holdTimer);
        zoomGesture.holdTimer = null;
        zoomGesture.holdingOrig = false;
        zoomGesture.wiping = true;
      }
    }

    if (zoomGesture.wiping) {
      const rect = stage.getBoundingClientRect();
      if (rect.width > 0) {
        zoomGesture.wipePct = ((e.clientX - rect.left) / rect.width) * 100;
        syncZoomVisuals();
      }
    }
  });

  stage.addEventListener("pointerup", endPointer);
  stage.addEventListener("pointercancel", endPointer);
  stage.addEventListener("lostpointercapture", endPointer);
  stage.addEventListener("click", (e) => {
    if (zoomGesture.suppressNextClick) {
      e.preventDefault();
      e.stopPropagation();
      zoomGesture.suppressNextClick = false;
    }
  });

  window.addEventListener("blur", () => {
    if (zoomGesture.pointerId !== null) {
      endPointer();
    }
  });
}

/* ==========================================================================
   MODE 2: Developer Protocol Inspector Mode (All Features Preserved + Dynamic 13 Count)
   ========================================================================== */

function renderScenarioSwitcher() {
  const order = ["kyoto_initial", "kyoto_relayout", "chaos_suite"];
  const tabs = order.map((id) => {
    const s = SCENARIOS[id];
    const active = appState.scenarioId === id ? "active" : "";
    return `<button type="button" class="scenario-tab ${active}" data-scenario="${id}">${escapeHtml(s.tabLabel)}</button>`;
  });
  tabs.push(
    `<button type="button" class="scenario-tab" data-jump-physics="1">4. R1–R4 画报物理避让透视 →</button>`,
  );
  el.scenarioSwitcher.innerHTML = tabs.join("");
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
    ? `Host Chrome · PrivacyAuditSheet 已预检 ${audit.frameCount} 帧摘要（${audit.eligibleCount} 帧入册，${audit.culledCount} 帧端侧预筛折叠）`
    : audit.explanation;

  const checks = [
    { label: "0 B Raw Image", ok: !audit.details.some((d) => d.includes("FORBIDDEN_IMAGE")) },
    { label: "0 Raw GPS", ok: !audit.details.some((d) => d.includes("FORBIDDEN_GPS")) },
    { label: "0 Raw PII", ok: !audit.details.some((d) => d.includes("FORBIDDEN_PII")) },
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
  const counts = getChaosCounts();
  const groups = [
    { key: "privacy", label: `A. 隐私防火墙外发反例 (${counts.privacy} 项)` },
    { key: "stream", label: `B. AG-UI 1.0 / A2UI v1.0 下行流反例 (${counts.stream} 项)` },
    { key: "action", label: `C. 上行离散动作反例 (${counts.action} 项)` },
  ];

  // Dynamically evaluate every case so badge reflects real verified pass count
  let verifiedBlocked = 0;
  for (const c of cases) {
    if (c.category === "privacy") {
      if (!evaluatePrivacyPayload(c.payload).passed) verifiedBlocked += 1;
    } else if (c.category === "action") {
      if (!evaluateUpstreamAction(c.action).passed) verifiedBlocked += 1;
    } else if (c.category === "stream") {
      const r = replaySessionToFrame(c.events, c.events.length - 1, CATALOG_SPEC);
      if (r.status === "blocked") verifiedBlocked += 1;
    }
  }

  el.chaosPanelTitle.textContent = `${counts.total} 项混沌与隐私防火墙反例自测`;
  el.chaosPassBadge.textContent = `${verifiedBlocked} / ${counts.total} 实测拦截`;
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
  if (activeRow && el.timelineList) {
    // Scroll only timeline container, never page window
    const rowTop = activeRow.offsetTop;
    const rowBottom = rowTop + activeRow.offsetHeight;
    if (rowTop < el.timelineList.scrollTop) {
      el.timelineList.scrollTop = rowTop;
    } else if (rowBottom > el.timelineList.scrollTop + el.timelineList.clientHeight) {
      el.timelineList.scrollTop = rowBottom - el.timelineList.clientHeight;
    }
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
              ${appState.compareOriginal ? "原图对照" : `用户预览 ${formatKelvin(heroGrade.tempDeltaK)} · ${sample.cameraMeta}`}
            </span>
            <button
              type="button"
              class="hero-lock-btn ${locked ? "locked" : ""}"
              id="hero-lock-toggle"
              title="切换封面锁图保护状态（记录精简上行 userAction）"
            >
              ${locked ? `${ICONS.lock}<span>已锁定封面</span>` : `${ICONS.unlock}<span>锁定封面</span>`}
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
              const appliedGrade = getAppliedFrameGrade(it.assetToken);
              const damp = frameMeta?.appliedDampingFactor;
              const filterCss = gradeToCssFilter(appliedGrade, appState.compareOriginal);
              return `
                <figure class="split-figure" data-split-token="${escapeHtml(it.assetToken)}">
                  <img src="${sample.src}" alt="${escapeHtml(sample.title)}" data-split-img="${escapeHtml(it.assetToken)}" style="filter: ${filterCss};" />
                  <span class="scene-tag">${escapeHtml((frameMeta?.sceneCategory ?? "daylight").toUpperCase())}</span>
                  ${
                    appliedGrade && !appState.compareOriginal
                      ? `<span class="sync-applied-tag" data-split-badge="${escapeHtml(it.assetToken)}">已同步 ${formatKelvin(appliedGrade.tempDeltaK)}${damp && damp < 1 ? ` ×${damp}` : ""}</span>`
                      : `<span class="sync-applied-tag" data-split-badge="${escapeHtml(it.assetToken)}" hidden></span>`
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
                  ? "已锁主图"
                  : "主图"
                : isNight
                  ? "夜景保护"
                  : effectiveGrade
                    ? formatKelvin(effectiveGrade.tempDeltaK)
                    : "日景";
              return `
                <div class="film-cell ${isNight ? "night-protected" : ""}">
                  <div class="film-thumb">
                    <img src="${sample.src}" alt="${escapeHtml(sample.title)}" data-film-img="${escapeHtml(fr.assetToken)}" style="filter: ${filterCss};" />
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
          <span class="strategy-title">同组调色对齐建议</span>
          <span class="strategy-algo">grading-engine.mjs · ${livePlan.targets.length} 同步 / ${livePlan.excluded.length} 排除</span>
        </div>
        <p class="strategy-summary">
          协议回放基准 <strong>-650K</strong> · 当前本地预览 <strong>${formatKelvin(livePlan.referenceGrade.tempDeltaK)}</strong>：可确定性同步至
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
              ? `预览 ${formatKelvin(livePlan.referenceGrade.tempDeltaK)}`
              : target
                ? `预计 ${formatKelvin(target.appliedGrade.tempDeltaK)} (×${target.dampingFactor})`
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
          <span class="deck-kicker" id="deck-kicker-preview">HOST CHROME · LOCAL KELVIN VERNIER (样例基准 -650K · 当前预览 ${formatKelvin(k)})</span>
          <span class="deck-title">端侧交互式色温偏移尺（实时 CSS Filter + 真实 grading-engine 计算）</span>
        </div>
        <div class="kelvin-readout">
          <button
            type="button"
            class="btn-secondary ${appState.compareOriginal ? "active" : ""}"
            id="btn-compare-original"
          >
            ${appState.compareOriginal ? "返回调色视图" : "对比原图"}
          </button>
          <span class="kelvin-val ${toneClass}" id="kelvin-val-readout">${appState.compareOriginal ? "原图" : formatKelvin(k)}</span>
        </div>
      </div>

      <div class="vernier-wrap">
        <div class="vernier-track">
          <div class="vernier-center-mark"></div>
          <div class="vernier-preset-mark" title="-650K 协议样例基准"></div>
          <div class="vernier-needle ${toneClass}" id="vernier-needle" style="left: ${pct}%;"></div>
          <input
            type="range"
            class="vernier-input"
            id="kelvin-slider"
            min="-1500"
            max="1500"
            step="25"
            value="${k}"
            aria-label="色温偏移尺 -1500K 到 +1500K"
          />
        </div>
        <div class="vernier-scale-positioned" aria-hidden="true">
          <span class="v-tick v-t-start">-1500</span>
          <span class="v-tick v-t-preset">-650</span>
          <span class="v-tick v-t-zero">无偏移</span>
          <span class="v-tick v-t-warm">+750</span>
          <span class="v-tick v-t-end">+1500</span>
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
            恢复 -650K 样例基准
          </button>
        </div>
        <span class="deck-status-note" id="deck-status-note">
          ${
            appState.appliedCount > 0
              ? `已同步至 ${targetCount} 张日景/黄金时刻 · 夜景灯笼图受保护`
              : "拖动游标实时重算 · 0 网络请求"
          }
        </span>
      </div>
    </section>
  `;

  const slider = document.getElementById("kelvin-slider");
  slider?.addEventListener("input", (e) => {
    const { exitedCompare } = applySliderScrubInput(appState, e.target.value);
    updateLiveGradingFeedback({ exitedCompare });
  });

  document.getElementById("btn-compare-original")?.addEventListener("click", () => {
    appState.compareOriginal = !appState.compareOriginal;
    renderAll();
  });

  document.getElementById("btn-apply-grade")?.addEventListener("click", () => {
    applyDaylightSync({ silentToast: false });
    renderAll();
  });

  document.getElementById("btn-undo-grade")?.addEventListener("click", () => {
    if (undoLastSync(false)) renderAll();
  });

  document.getElementById("btn-reset-kelvin")?.addEventListener("click", () => {
    appState.kelvinDraft = PRESET_COOL_GRADE.tempDeltaK;
    appState.compareOriginal = false;
    renderAll();
  });
}

function updateLiveGradingFeedback({ exitedCompare = false } = {}) {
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
  const deckKicker = document.getElementById("deck-kicker-preview");
  if (deckKicker) {
    deckKicker.textContent = `HOST CHROME · LOCAL KELVIN VERNIER (样例基准 -650K · 当前预览 ${formatKelvin(k)})`;
  }
  const relayoutPreviewPill = document.getElementById("relayout-preview-kelvin");
  if (relayoutPreviewPill) {
    relayoutPreviewPill.textContent = `用户预览 ${formatKelvin(k)}`;
  }
  const compareBtn = document.getElementById("btn-compare-original");
  if (compareBtn) {
    compareBtn.classList.remove("active");
    compareBtn.textContent = "对比原图";
  }
  const heroImg = document.getElementById("hero-preview-img");
  if (heroImg) {
    heroImg.style.filter = gradeToCssFilter(plan.referenceGrade, false);
  }
  const heroHud = document.getElementById("hero-grade-hud");
  if (heroHud) {
    const sample = getSampleMeta(DEFAULT_HERO_TOKEN);
    heroHud.textContent = `用户预览 ${formatKelvin(k)} · ${sample.cameraMeta}`;
  }

  // Keep FilmStrip hero thumbnail synced live; if exiting compare mode, restore all filmstrip & split-spread applied filters
  el.a2uiSurfaceRoot.querySelectorAll("[data-film-img]").forEach((img) => {
    const tok = img.getAttribute("data-film-img");
    if (tok === DEFAULT_HERO_TOKEN || exitedCompare) {
      const effectiveGrade = getEffectiveFrameGrade(tok, plan);
      img.style.filter = gradeToCssFilter(effectiveGrade, false);
    }
  });

  if (exitedCompare) {
    el.a2uiSurfaceRoot.querySelectorAll("[data-split-img]").forEach((img) => {
      const tok = img.getAttribute("data-split-img");
      const frameMeta = appState.workingFrames.find((f) => f.assetToken === tok);
      const appliedGrade = getAppliedFrameGrade(tok);
      const damp = frameMeta?.appliedDampingFactor;
      img.style.filter = gradeToCssFilter(appliedGrade, false);
      const badge = el.a2uiSurfaceRoot.querySelector(`[data-split-badge="${CSS.escape(tok)}"]`);
      if (badge) {
        if (appliedGrade) {
          badge.hidden = false;
          badge.textContent = `已同步 ${formatKelvin(appliedGrade.tempDeltaK)}${damp && damp < 1 ? ` ×${damp}` : ""}`;
        } else {
          badge.hidden = true;
        }
      }
    });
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
      <div class="chaos-matrix-title">全部 ${cases.length} 项混沌与防火墙反例验证总览（点击任意一项即时复现）</div>
      <div class="chaos-matrix-grid">
        ${cases
          .map(
            (c, i) => `
            <button type="button" class="matrix-item ${c.id === appState.chaosCaseId ? "active" : ""}" data-matrix-id="${c.id}" title="${escapeHtml(c.expectedError)}">
              <span>${i + 1}. ${escapeHtml(c.shortLabel)}</span>
              <span class="matrix-item-code">${escapeHtml(c.expectedError)}</span>
            </button>`,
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
            ? "已完成极简留白原地重排（editorial_classic → minimal_whitespace），锁定封面与手调参数 100% 原样保留。"
            : "准备执行增量重排：封面主图已锁定，播放至第 8–9 帧观察原地无损切换。"
        }
      </div>
      <div class="relayout-pills">
        <span class="mono-pill success">已锁 kyoto_alley_hero</span>
        <span class="mono-pill">样例基准 -650K</span>
        <span class="mono-pill success" id="relayout-preview-kelvin">用户预览 ${formatKelvin(appState.kelvinDraft)}</span>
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
          <summary>AG-UI 策展推理轨迹（${replayState.reasoningSteps.length} 步 · foliozero.reasoning.v1）</summary>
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
  if (appState.viewMode === "physics") {
    renderPhysicsMode();
    return;
  }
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

/* ==========================================================================
   Event Wiring (Experience Mode + Inspector Mode + Keyboard Accessibility)
   ========================================================================== */

el.togglePhysicsBtn?.addEventListener("click", () => {
  switchViewMode(appState.viewMode === "physics" ? "experience" : "physics");
});

el.openPhysicsFromEvidence?.addEventListener("click", () => {
  switchViewMode("physics");
});

el.toggleViewBtn.addEventListener("click", () => {
  switchViewMode(appState.viewMode === "inspector" ? "experience" : "inspector");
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
  } catch {
    // ignore storage errors
  }
  updateThemeUI();
});

// In-Phone Experience Controls
el.expZeroKbBtn.addEventListener("click", () => {
  if (appState.expAuditOpen) {
    closePhoneDrawers({ restoreFocus: true });
  } else {
    openAuditDrawer(el.expZeroKbBtn);
  }
});

el.expOpenAuditDrawerBtn.addEventListener("click", () => {
  openAuditDrawer(el.expOpenAuditDrawerBtn);
});

el.expSheetBackdrop.addEventListener("click", () => {
  closePhoneDrawers({ restoreFocus: true });
});

el.expStyleBtn.addEventListener("click", () => {
  triggerExperienceStep(2, el.expStyleBtn);
});

el.expHeroTrigger.addEventListener("click", () => {
  openDarkroomZoom();
});

el.expZoomClose.addEventListener("click", () => {
  closeDarkroomZoom();
});

el.expLockToggle.addEventListener("click", () => {
  appState.coverLockedOverride = !appState.coverLockedOverride;
  recordUserAction(appState.coverLockedOverride ? "lock_cover" : "unlock_cover", {
    assetToken: DEFAULT_HERO_TOKEN,
  });
  const msg = appState.coverLockedOverride
    ? "已锁定封面主图，后续重排不会覆盖封面。"
    : "已解除封面锁定。";
  appState.expFeedback = { tone: "amber", text: msg };
  showToast(msg);
  renderExperienceMode(getLiveGradePlan());
});

// Integrated Kelvin Vernier — rAF throttled, zero filter lag while scrubbing
el.expKelvinSlider.addEventListener("pointerdown", () => {
  cancelRevealAnimation();
  appState.isScrubbing = true;
  el.expHeroImg.classList.add("is-scrubbing");
  el.expZoomGradedImg.classList.add("is-scrubbing");
});

const endScrubbing = () => {
  if (!appState.isScrubbing) return;
  appState.isScrubbing = false;
  el.expHeroImg.classList.remove("is-scrubbing");
  el.expZoomGradedImg.classList.remove("is-scrubbing");
};

el.expKelvinSlider.addEventListener("pointerup", endScrubbing);
el.expKelvinSlider.addEventListener("pointercancel", endScrubbing);
el.expKelvinSlider.addEventListener("change", endScrubbing);

el.expKelvinSlider.addEventListener("input", (e) => {
  cancelRevealAnimation({ syncVisuals: false });
  const { exitedCompare } = applySliderScrubInput(appState, e.target.value);
  if (exitedCompare) {
    appState.pendingCompareExitSync = true;
  }

  if (!appState.scrubRafId) {
    appState.scrubRafId = requestAnimationFrame(() => {
      appState.scrubRafId = null;
      const restoreCompareDependents = appState.pendingCompareExitSync;
      appState.pendingCompareExitSync = false;
      updateExperienceScrubFrame({ restoreCompareDependents });
    });
  }
});

el.expBtnCompare.addEventListener("click", () => {
  appState.compareOriginal = !appState.compareOriginal;
  renderExperienceMode(getLiveGradePlan());
});

el.expBtnApply.addEventListener("click", () => {
  cancelRevealAnimation();
  appState.expAuditOpen = false;
  appState.expGuardCaseId = null;
  appState.compareOriginal = false;
  const { plan, changed } = applyDaylightSync({ silentToast: false });
  if (changed) {
    appState.expActiveStep = 1;
    appState.expCompletedSteps.add(1);
    const museumApplied = getAppliedFrameGrade(MUSEUM_TOKEN);
    const cafeApplied = getAppliedFrameGrade(CAFE_TOKEN);
    appState.expFeedback = {
      tone: "sky",
      text: `已将 ${formatKelvin(plan.referenceGrade.tempDeltaK)} 同步至 2 张日景（庭院 ${formatKelvin(
        museumApplied?.tempDeltaK ?? 0,
      )} · 咖啡馆 ${formatKelvin(cafeApplied?.tempDeltaK ?? 0)}），雨夜灯笼保留原色。`,
    };
  } else {
    showToast("当前两张日景已是该色温，无需重复同步");
  }
  renderExperienceMode(getLiveGradePlan());
});

el.expBtnUndo.addEventListener("click", () => {
  cancelRevealAnimation();
  if (undoLastSync(false)) {
    renderExperienceMode(getLiveGradePlan());
  }
});

// Right Column 3-Step Guide Cards & Evidence Toggle
el.expGuidedSteps.addEventListener("click", (e) => {
  const card = e.target.closest("[data-exp-step]");
  if (!card) return;
  triggerExperienceStep(Number(card.getAttribute("data-exp-step")), card);
});

el.expToggleEvidenceBtn.addEventListener("click", () => {
  appState.expEvidenceOpen = !appState.expEvidenceOpen;
  renderExperienceMode(getLiveGradePlan());
});

// Inspector Mode Event Listeners
el.scenarioSwitcher.addEventListener("click", (e) => {
  if (e.target.closest("[data-jump-physics]")) {
    switchViewMode("physics");
    return;
  }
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

// Keyboard accessibility:
// - Escape closes in-phone drawers or darkroom zoom in Experience Mode
// - Space never steals button/link/input activation; Arrow keys never steal range slider
window.addEventListener("keydown", (e) => {
  if (appState.viewMode === "experience") {
    if (e.key === "Escape") {
      if (appState.expAuditOpen || appState.expGuardCaseId) {
        e.preventDefault();
        closePhoneDrawers({ restoreFocus: true });
      } else if (appState.expZoomOpen) {
        e.preventDefault();
        closeDarkroomZoom();
      }
    }
    return;
  }

  // Inspector mode shortcuts
  const target = e.target;
  const tag = target?.tagName ?? "";
  const isInteractive =
    ["INPUT", "TEXTAREA", "SELECT", "BUTTON", "A", "SUMMARY"].includes(tag) ||
    target?.getAttribute?.("role") === "button";

  if (e.code === "Space") {
    if (isInteractive) return;
    e.preventDefault();
    if (appState.playing) stopPlayback();
    else startPlayback();
  } else if (e.code === "ArrowRight") {
    if (["INPUT", "TEXTAREA", "SELECT"].includes(tag)) return;
    e.preventDefault();
    el.btnStep.click();
  } else if (e.code === "ArrowLeft") {
    if (["INPUT", "TEXTAREA", "SELECT"].includes(tag)) return;
    e.preventDefault();
    el.btnPrev.click();
  }
});

/* ==========================================================================
   MODE 3 (P2.1): Artboard R1–R4 Physical Solver X-Ray Lab
   ========================================================================== */

const physOffscreenCanvas = document.createElement("canvas");
physOffscreenCanvas.width = 16;
physOffscreenCanvas.height = 16;
const physOffscreenCtx = physOffscreenCanvas.getContext("2d", { willReadFrequently: true });
let physRafPending = false;

function getActivePhysicsScene() {
  return PHYSICS_SCENES[appState.physSceneId] ?? PHYSICS_SCENES.pet_golden;
}

function sample16x16PixelsFromStageImage(solvedBox, crop) {
  const img = el.physPhotoImg;
  if (!img || !img.complete || !img.naturalWidth || !physOffscreenCtx) {
    return compute16x16LuminanceStats(null);
  }
  const scene = getActivePhysicsScene();
  const scaleX = img.naturalWidth / Math.max(1, scene.pixelSize[0]);
  const scaleY = img.naturalHeight / Math.max(1, scene.pixelSize[1]);

  const u0 = solvedBox.x / CANVAS_WIDTH;
  const v0 = solvedBox.y / CANVAS_HEIGHT;
  const uw = solvedBox.w / CANVAS_WIDTH;
  const vh = solvedBox.h / CANVAS_HEIGHT;

  const sx = Math.max(0, (crop.x + u0 * crop.w) * scaleX);
  const sy = Math.max(0, (crop.y + v0 * crop.h) * scaleY);
  const sw = Math.max(8, Math.min(img.naturalWidth - sx, uw * crop.w * scaleX));
  const sh = Math.max(8, Math.min(img.naturalHeight - sy, vh * crop.h * scaleY));

  try {
    physOffscreenCtx.clearRect(0, 0, 16, 16);
    physOffscreenCtx.drawImage(img, sx, sy, sw, sh, 0, 0, 16, 16);
    const rgba = physOffscreenCtx.getImageData(0, 0, 16, 16).data;
    const loupeCtx = el.physLoupeCanvas?.getContext("2d");
    if (loupeCtx) {
      loupeCtx.clearRect(0, 0, 16, 16);
      loupeCtx.drawImage(physOffscreenCanvas, 0, 0);
    }
    return compute16x16LuminanceStats(rgba);
  } catch {
    return compute16x16LuminanceStats(null);
  }
}

function renderPhysicsStaticControls() {
  if (!el.physSceneSwitcher) return;
  const scene = getActivePhysicsScene();

  el.physSceneSwitcher.innerHTML = Object.values(PHYSICS_SCENES)
    .map(
      (s) => `
      <button type="button" class="scenario-tab ${s.id === scene.id ? "active" : ""}" data-phys-scene="${s.id}">
        ${escapeHtml(s.tabLabel)}
      </button>`,
    )
    .join("");

  el.physInkPresets.innerHTML = scene.inkPresets
    .map(
      (p) => `
      <button type="button" class="phys-ink-btn ${appState.physInkHex === p.hex ? "active" : ""}" data-phys-ink="${escapeHtml(p.hex)}">
        <span class="phys-ink-swatch" style="background:${escapeHtml(p.hex)};"></span>
        <span>${escapeHtml(p.label)} (${escapeHtml(p.hex)})</span>
      </button>`,
    )
    .join("");

  el.physRuleToggles.querySelectorAll("[data-rule-toggle]").forEach((btn) => {
    const r = btn.getAttribute("data-rule-toggle");
    const on =
      r === "R1" ? appState.physEnableR1 : r === "R2" ? appState.physEnableR2 : appState.physEnableR4;
    btn.classList.toggle("active", on);
    btn.setAttribute("aria-pressed", String(on));
  });

  el.physMaskPresets.querySelectorAll("[data-mask]").forEach((btn) => {
    const m = btn.getAttribute("data-mask");
    const z = Number(btn.getAttribute("data-zoom"));
    const active = appState.physRequestedMask === m && Math.abs(appState.physRequestedZoom - z) < 0.02;
    btn.classList.toggle("active", active);
  });

  const wireJsonStr = JSON.stringify(scene.outboundWirePayload);
  el.physWireBytesPill.textContent = `0 B Raw Image · ${new TextEncoder().encode(wireJsonStr).length} B JSON`;
  el.physWireJson.innerHTML = highlightJson(scene.outboundWirePayload);
}

function updatePhysicsFrameFast() {
  if (!el.physicsView || appState.viewMode !== "physics") return;
  const scene = getActivePhysicsScene();

  if (el.physPhotoImg.getAttribute("src") !== scene.sampleSrc) {
    el.physPhotoImg.setAttribute("src", scene.sampleSrc);
  }
  el.physHeadlineText.textContent = scene.headlineText;
  el.physSublineText.textContent = scene.sublineText;
  el.physSchemaPill.textContent = `foliozero.artboard/1.0 · ${scene.archetype} · 1200×1600`;

  const result = runInteractivePhysicsPass({
    scene,
    pointerTextBox: appState.physPointerBox,
    inkHex: appState.physInkHex,
    requestedMask: appState.physRequestedMask,
    requestedZoom: appState.physRequestedZoom,
    enableR1: appState.physEnableR1,
    enableR2: appState.physEnableR2,
    enableR4: appState.physEnableR4,
    sample16x16AtCanvasRect: sample16x16PixelsFromStageImage,
  });

  const { r1, r2, r4, elapsedMs } = result;
  el.physFpsPill.textContent = `端侧求解 ${elapsedMs.toFixed(2)} ms`;

  // Apply R1 mask & zoom visual state
  el.physPhotoMaskWrap.classList.toggle("mask-circle", r1.effectiveMask === "circle");
  el.physPhotoMaskWrap.classList.toggle("mask-torn", r1.effectiveMask === "tornEdge");
  el.physPhotoImg.style.transform =
    r1.effectiveZoom > 1.01 ? `scale(${r1.effectiveZoom.toFixed(2)})` : "none";

  // Render Protected Face / Pet Safe Zones
  const collidedSet = new Set(r2.collidedZoneIds);
  el.physZonesLayer.innerHTML = r1.protectedZones
    .map((z) => {
      const left = (z.safeRect.x / CANVAS_WIDTH) * 100;
      const top = (z.safeRect.y / CANVAS_HEIGHT) * 100;
      const width = (z.safeRect.w / CANVAS_WIDTH) * 100;
      const height = (z.safeRect.h / CANVAS_HEIGHT) * 100;
      const isHit = collidedSet.has(z.id);
      const stateCls = isHit ? (r2.avoided ? "is-colliding" : "is-violated") : "";
      const tagLabel =
        z.kind === "pet"
          ? `PET SAFE ZONE · ${z.note}`
          : `FACE SAFE ZONE · ${z.note}`;
      return `
        <div
          class="phys-safe-zone ${z.minor ? "minor" : ""} ${stateCls}"
          style="left:${left.toFixed(2)}%;top:${top.toFixed(2)}%;width:${width.toFixed(2)}%;height:${height.toFixed(2)}%;"
        >
          <span class="phys-zone-tag">${escapeHtml(tagLabel)}</span>
        </div>`;
    })
    .join("");

  // R2 Ghost pointer drop box & vector arrow
  if (r2.collided && r2.avoided && r2.distance > 2) {
    el.physGhostBox.hidden = false;
    el.physGhostBox.style.left = `${((r2.rawBox.x / CANVAS_WIDTH) * 100).toFixed(2)}%`;
    el.physGhostBox.style.top = `${((r2.rawBox.y / CANVAS_HEIGHT) * 100).toFixed(2)}%`;
    el.physGhostBox.style.width = `${((r2.rawBox.w / CANVAS_WIDTH) * 100).toFixed(2)}%`;
    el.physGhostBox.style.height = `${((r2.rawBox.h / CANVAS_HEIGHT) * 100).toFixed(2)}%`;

    const x1 = r2.rawBox.x + r2.rawBox.w * 0.5;
    const y1 = r2.rawBox.y + r2.rawBox.h * 0.5;
    const x2 = r2.solvedBox.x + r2.solvedBox.w * 0.5;
    const y2 = r2.solvedBox.y + r2.solvedBox.h * 0.5;
    el.physVectorLine.setAttribute("x1", x1.toFixed(1));
    el.physVectorLine.setAttribute("y1", y1.toFixed(1));
    el.physVectorLine.setAttribute("x2", x2.toFixed(1));
    el.physVectorLine.setAttribute("y2", y2.toFixed(1));
    el.physVectorLine.setAttribute("visibility", "visible");
  } else {
    el.physGhostBox.hidden = true;
    el.physVectorLine.setAttribute("visibility", "hidden");
  }

  // Position live solved headline node + R4 OKLCH / Badge styling
  const sb = r2.solvedBox;
  el.physHeadlineNode.style.left = `${((sb.x / CANVAS_WIDTH) * 100).toFixed(2)}%`;
  el.physHeadlineNode.style.top = `${((sb.y / CANVAS_HEIGHT) * 100).toFixed(2)}%`;
  el.physHeadlineNode.style.width = `${((sb.w / CANVAS_WIDTH) * 100).toFixed(2)}%`;
  el.physHeadlineNode.style.height = `${((sb.h / CANVAS_HEIGHT) * 100).toFixed(2)}%`;
  el.physHeadlineNode.setAttribute("aria-valuenow", String(Math.round(sb.y)));
  el.physHeadlineNode.classList.toggle(
    "is-violating",
    (r2.collided && !r2.avoided) || r4.action === "disabledViolation",
  );

  el.physHeadlinePlate.style.color = r4.fgHexSolved;
  if (r4.badgeFill) {
    el.physHeadlinePlate.classList.add("has-badge");
    el.physHeadlinePlate.style.backgroundColor = r4.badgeFill;
  } else {
    el.physHeadlinePlate.classList.remove("has-badge");
    el.physHeadlinePlate.style.backgroundColor = "transparent";
  }

  const r2ChipPart = r2.collided
    ? r2.avoided
      ? `R2 ${r2.directionLabel} Δ(${r2.dx >= 0 ? "+" : ""}${r2.dx}, ${r2.dy >= 0 ? "+" : ""}${r2.dy})`
      : "✕ R2 关闭 · 标题压脸冲突"
    : "R2 无遮挡";
  const r4ChipPart =
    r4.action === "autoBadge"
      ? `R4 纸托 ${r4.finalContrast.toFixed(1)}:1`
      : r4.action === "lightness"
        ? `R4 OKLCH ${r4.finalContrast.toFixed(1)}:1`
        : `${r4.finalContrast.toFixed(1)}:1`;
  el.physHeadlineChip.textContent = `${r2ChipPart} · ${r4ChipPart}`;

  // Update R1 Telemetry Card
  const r1Changed = r1.changes.length > 0;
  const r1Broken = r1.finalCoverage < 0.95;
  el.physR1Card.className = `panel-card phys-rule-card ${r1Broken ? "active-danger" : r1Changed ? "active-amber" : ""}`;
  el.physR1Badge.className = `mono-pill ${r1Broken ? "danger" : "success"}`;
  el.physR1Badge.textContent = r1Broken
    ? "R1 · FACE CLIPPED"
    : r1Changed
      ? `R1 · ${r1.changes[0].action}`
      : "R1 · SAFE CROP";
  el.physR1Coverage.textContent = `主体完整度 ${(r1.finalCoverage * 100).toFixed(0)}%`;
  el.physR1Detail.textContent = r1Changed
    ? r1.changes.map((c) => c.detail).join("；")
    : r1Broken
      ? `R1 已关闭：当前遮罩/放大裁掉主体面部（仅保留 ${(r1.finalCoverage * 100).toFixed(0)}% < 95%）`
      : `受保护安全区 ${r1.protectedZones.length} 处 · 插值放大 ${r1.upscalePct.toFixed(1)}%（严禁像素糊化）`;

  // Update R2 Telemetry Card
  el.physR2Card.className = `panel-card phys-rule-card ${
    r2.collided ? (r2.avoided ? "active-amber" : "active-danger") : ""
  }`;
  el.physR2Badge.className = `mono-pill ${
    r2.collided ? (r2.avoided ? "success" : "danger") : ""
  }`;
  el.physR2Badge.textContent = r2.collided
    ? r2.avoided
      ? "R2 · SAT PUSH-OFF"
      : "R2 · COLLISION"
    : "R2 · CLEAR";
  el.physR2Vector.textContent = `Δ(${r2.dx >= 0 ? "+" : ""}${r2.dx}, ${r2.dy >= 0 ? "+" : ""}${r2.dy}) px`;
  el.physR2Detail.textContent = r2.change
    ? r2.change.detail
    : r2.collided
      ? `R2 已关闭：标题直接压在「${r2.collidedNotes.join("、")}」上（典型 AI 盲排翻车）`
      : "标题与全部人脸/宠物安全框保持分离轴净距，零压脸遮挡。";

  // Update R4 Telemetry Card
  el.physR4Badge.className = `mono-pill ${r4.action === "disabledViolation" ? "danger" : "success"}`;
  el.physR4Badge.textContent =
    r4.action === "autoBadge"
      ? "R4 · AUTO PAPER BADGE"
      : r4.action === "lightness"
        ? "R4 · OKLCH SHIFT"
        : r4.action === "disabledViolation"
          ? "R4 · LOW CONTRAST"
          : "R4 · WCAG PASS";
  el.physR4Lum.textContent = `L=${r4.meanLum.toFixed(2)} · σ=${r4.stdLum.toFixed(2)}`;
  el.physR4Contrast.textContent = `${r4.rawContrast.toFixed(2)}:1 → ${r4.finalContrast.toFixed(2)}:1`;
  el.physR4Oklch.textContent = `H=${Math.round(r4.hueDeg)}° · ΔL=${r4.deltaL >= 0 ? "+" : ""}${r4.deltaL.toFixed(2)}`;
  el.physR4SwatchReadout.textContent = r4.badgeFill
    ? `${r4.fgHexSolved} + 纸托`
    : `${r4.fgHexOriginal} → ${r4.fgHexSolved}`;
  el.physR4Detail.textContent = r4.detail;

  el.physLiveBanner.textContent = r2.collided && r2.avoided
    ? `已触发 R2 分离轴弹开：${r2.change?.detail ?? ""}；同时 ${r4.detail}`
    : `${r4.detail}（随时拖动标题压向脸部或亮草地测试）。`;
}

function schedulePhysicsFrame() {
  if (physRafPending) return;
  physRafPending = true;
  requestAnimationFrame(() => {
    physRafPending = false;
    updatePhysicsFrameFast();
  });
}

function renderPhysicsMode() {
  renderPhysicsStaticControls();
  updatePhysicsFrameFast();
}

function stopPhysicsAutoDemo() {
  if (appState.physAutoDemoRafId) {
    cancelAnimationFrame(appState.physAutoDemoRafId);
    appState.physAutoDemoRafId = null;
  }
  if (appState.physAutoDemoActive) {
    appState.physAutoDemoActive = false;
    if (el.physAutoDemoBtn) {
      el.physAutoDemoBtn.setAttribute("aria-pressed", "false");
      el.physDemoIcon.textContent = "▶";
      el.physDemoLabel.textContent = "15s 自动巡航演示";
    }
  }
}

function startPhysicsAutoDemo() {
  stopPhysicsAutoDemo();
  appState.physEnableR1 = true;
  appState.physEnableR2 = true;
  appState.physEnableR4 = true;
  appState.physAutoDemoActive = true;
  el.physAutoDemoBtn.setAttribute("aria-pressed", "true");
  el.physDemoIcon.textContent = "■";
  el.physDemoLabel.textContent = "停止自动演示";
  renderPhysicsStaticControls();

  const durationMs = 15000;
  const tStart = performance.now();

  const step = (now) => {
    if (!appState.physAutoDemoActive || appState.viewMode !== "physics") {
      stopPhysicsAutoDemo();
      return;
    }
    const elapsed = (now - tStart) % durationMs;
    const scene = getActivePhysicsScene();
    const heroFace = scene.faces.find((f) => !f.minor) ?? scene.faces[0];
    const faceCenterX = (heroFace.box[0] + heroFace.box[2] * 0.5) * CANVAS_WIDTH;
    const faceCenterY = (heroFace.box[1] + heroFace.box[3] * 0.5) * CANVAS_HEIGHT;
    const boxW = scene.defaultTextBox.w;
    const boxH = scene.defaultTextBox.h;

    if (elapsed < 5200) {
      // Phase 1: Sweep straight across face/pet safe zone -> R2 8-dir push-off + amber halo
      const p = elapsed / 5200;
      const angle = p * Math.PI * 2;
      appState.physRequestedMask = "rect";
      appState.physRequestedZoom = 1.0;
      appState.physInkHex = scene.inkPresets[0].hex;
      appState.physPointerBox = {
        x: faceCenterX - boxW * 0.5 + Math.cos(angle) * 135,
        y: faceCenterY - boxH * 0.5 + Math.sin(angle) * 155,
        w: boxW,
        h: boxH,
      };
    } else if (elapsed < 10500) {
      // Phase 2: Sweep across bright grass/wall & busy foreground -> R4 16x16 OKLCH + autoBadge
      const p = (elapsed - 5200) / 5300;
      appState.physRequestedMask = "rect";
      appState.physRequestedZoom = 1.0;
      appState.physInkHex = scene.inkPresets[1]?.hex ?? scene.inkPresets[0].hex;
      appState.physPointerBox = {
        x: 160 + Math.sin(p * Math.PI) * 140,
        y: 720 + p * 610,
        w: boxW,
        h: boxH,
      };
    } else {
      // Phase 3: R1 Circle Mask torture test -> auto safe-rect downgrade, settling cleanly
      const p = (elapsed - 10500) / 4500;
      const maskTest = p < 0.68;
      const changedMask =
        appState.physRequestedMask !== (maskTest ? "circle" : "rect");
      appState.physRequestedMask = maskTest ? "circle" : "rect";
      appState.physRequestedZoom = maskTest ? 1.35 : 1.0;
      appState.physInkHex = scene.inkPresets[0].hex;
      appState.physPointerBox = { ...scene.defaultTextBox };
      if (changedMask) {
        renderPhysicsStaticControls();
      }
    }

    updatePhysicsFrameFast();
    appState.physAutoDemoRafId = requestAnimationFrame(step);
  };

  appState.physAutoDemoRafId = requestAnimationFrame(step);
}

function initPhysicsLab() {
  if (!el.physicsView) return;

  el.physPhotoImg.addEventListener("load", () => {
    if (appState.viewMode === "physics") {
      updatePhysicsFrameFast();
    }
  });

  el.physSceneSwitcher.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-phys-scene]");
    if (!btn) return;
    stopPhysicsAutoDemo();
    const nextId = btn.getAttribute("data-phys-scene");
    if (!PHYSICS_SCENES[nextId]) return;
    appState.physSceneId = nextId;
    const sc = PHYSICS_SCENES[nextId];
    appState.physPointerBox = { ...sc.defaultTextBox };
    appState.physInkHex = sc.inkPresets[0].hex;
    appState.physRequestedMask = "rect";
    appState.physRequestedZoom = 1.0;
    renderPhysicsMode();
  });

  el.physAutoDemoBtn.addEventListener("click", () => {
    if (appState.physAutoDemoActive) {
      stopPhysicsAutoDemo();
    } else {
      startPhysicsAutoDemo();
    }
  });

  el.physSnapFaceBtn.addEventListener("click", () => {
    stopPhysicsAutoDemo();
    const sc = getActivePhysicsScene();
    appState.physPointerBox = { ...sc.defaultTextBox };
    updatePhysicsFrameFast();
  });

  el.physSnapSafeBtn.addEventListener("click", () => {
    stopPhysicsAutoDemo();
    const sc = getActivePhysicsScene();
    appState.physPointerBox = { ...sc.safePresetBox };
    updatePhysicsFrameFast();
  });

  el.physBackExpBtn.addEventListener("click", () => {
    switchViewMode("experience");
  });

  el.physRuleToggles.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-rule-toggle]");
    if (!btn) return;
    stopPhysicsAutoDemo();
    const r = btn.getAttribute("data-rule-toggle");
    if (r === "R1") appState.physEnableR1 = !appState.physEnableR1;
    if (r === "R2") appState.physEnableR2 = !appState.physEnableR2;
    if (r === "R4") appState.physEnableR4 = !appState.physEnableR4;
    renderPhysicsMode();
  });

  el.physInkPresets.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-phys-ink]");
    if (!btn) return;
    stopPhysicsAutoDemo();
    appState.physInkHex = btn.getAttribute("data-phys-ink");
    renderPhysicsMode();
  });

  el.physMaskPresets.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-mask]");
    if (!btn) return;
    stopPhysicsAutoDemo();
    appState.physRequestedMask = btn.getAttribute("data-mask");
    appState.physRequestedZoom = Number(btn.getAttribute("data-zoom")) || 1.0;
    renderPhysicsMode();
  });

  el.physCopyWireBtn.addEventListener("click", async () => {
    const sc = getActivePhysicsScene();
    try {
      await navigator.clipboard.writeText(JSON.stringify(sc.outboundWirePayload, null, 2));
      showToast("已复制 0 B 原图脱敏画报请求 JSON");
    } catch {
      showToast("复制失败，请手动选中复制");
    }
  });

  // 60fps Pointer & Touch Dragging across the 1200x1600 Artboard Stage
  const dragState = {
    pointerId: null,
    offsetX: 0,
    offsetY: 0,
  };

  const movePointerTo = (clientX, clientY) => {
    const rect = el.physCanvasFrame.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const canvasX = ((clientX - rect.left) / rect.width) * CANVAS_WIDTH;
    const canvasY = ((clientY - rect.top) / rect.height) * CANVAS_HEIGHT;
    appState.physPointerBox = {
      ...appState.physPointerBox,
      x: canvasX - dragState.offsetX,
      y: canvasY - dragState.offsetY,
    };
    schedulePhysicsFrame();
  };

  el.physCanvasFrame.addEventListener("pointerdown", (e) => {
    if (e.button !== 0 && e.pointerType === "mouse") return;
    stopPhysicsAutoDemo();
    const rect = el.physCanvasFrame.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const canvasX = ((e.clientX - rect.left) / rect.width) * CANVAS_WIDTH;
    const canvasY = ((e.clientY - rect.top) / rect.height) * CANVAS_HEIGHT;

    const onHeadline = Boolean(e.target.closest("#phys-headline-node"));
    if (onHeadline) {
      // Anchor offset to current visual solved box so grabbing feels natural
      const curLeftPct = parseFloat(el.physHeadlineNode.style.left || "0") / 100;
      const curTopPct = parseFloat(el.physHeadlineNode.style.top || "0") / 100;
      dragState.offsetX = canvasX - curLeftPct * CANVAS_WIDTH;
      dragState.offsetY = canvasY - curTopPct * CANVAS_HEIGHT;
    } else {
      dragState.offsetX = appState.physPointerBox.w * 0.5;
      dragState.offsetY = appState.physPointerBox.h * 0.5;
    }

    dragState.pointerId = e.pointerId;
    el.physHeadlineNode.classList.add("is-dragging");
    try {
      el.physCanvasFrame.setPointerCapture(e.pointerId);
    } catch {
      // ignore synthetic events
    }
    movePointerTo(e.clientX, e.clientY);
  });

  el.physCanvasFrame.addEventListener("pointermove", (e) => {
    if (dragState.pointerId !== e.pointerId) return;
    movePointerTo(e.clientX, e.clientY);
  });

  const endDrag = (e) => {
    if (dragState.pointerId !== null && (!e || dragState.pointerId === e.pointerId)) {
      dragState.pointerId = null;
      el.physHeadlineNode.classList.remove("is-dragging");
    }
  };

  el.physCanvasFrame.addEventListener("pointerup", endDrag);
  el.physCanvasFrame.addEventListener("pointercancel", endDrag);
  el.physCanvasFrame.addEventListener("lostpointercapture", () => endDrag(null));

  // Keyboard arrow nudging when headline node is focused
  el.physHeadlineNode.addEventListener("keydown", (e) => {
    const stepPx = e.shiftKey ? 48 : 22;
    let moved = false;
    if (e.key === "ArrowUp") { appState.physPointerBox.y -= stepPx; moved = true; }
    if (e.key === "ArrowDown") { appState.physPointerBox.y += stepPx; moved = true; }
    if (e.key === "ArrowLeft") { appState.physPointerBox.x -= stepPx; moved = true; }
    if (e.key === "ArrowRight") { appState.physPointerBox.x += stepPx; moved = true; }
    if (moved) {
      e.preventDefault();
      e.stopPropagation();
      stopPhysicsAutoDemo();
      schedulePhysicsFrame();
    }
  });
}

// Deep-linking support:
// Default: Experience Mode (?view=experience, ?step=1|2|3)
// Physics X-Ray Lab: ?view=physics or ?mode=physics (&demo=1)
// Developer Inspector: ?view=inspector or ?mode=initial|relayout|chaos&case=<id>
let initialExpStep = 0;
let initialPhysDemo = false;
(function initFromQuery() {
  try {
    const params = new URLSearchParams(window.location.search);
    const view = params.get("view");
    const mode = params.get("mode");
    const step = params.get("step");

    if (view === "physics" || mode === "physics") {
      appState.viewMode = "physics";
      const sc = params.get("scene");
      if (sc && PHYSICS_SCENES[sc]) {
        appState.physSceneId = sc;
        appState.physPointerBox = { ...PHYSICS_SCENES[sc].defaultTextBox };
        appState.physInkHex = PHYSICS_SCENES[sc].inkPresets[0].hex;
      }
      initialPhysDemo = params.get("demo") === "1";
    } else if (view === "inspector" || mode === "relayout" || mode === "chaos" || mode === "initial") {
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
  } catch {
    // ignore invalid query
  }
})();

initPaletteBar();
initZoomStageGestures();
initPhysicsLab();
updateThemeUI();
updateViewModeUI(false);
updatePlayButton();
renderAll();
if (appState.viewMode === "experience" && initialExpStep > 0) {
  triggerExperienceStep(initialExpStep);
} else if (appState.viewMode === "physics" && initialPhysDemo) {
  startPhysicsAutoDemo();
}
