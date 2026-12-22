import { CATALOG_SPEC, SCENARIOS } from "./data/scenarios.js";
import {
  evaluatePrivacyPayload,
  getByJsonPointer,
  replaySessionToFrame,
  utf8ByteLength,
} from "./protocol-engine.js";
import { rankItems } from "./scoring-engine.js";

const SCENARIO_ORDER = ["compare_hotels", "cull_burst", "chaos_suite"];

const appState = {
  scenarioId: "compare_hotels",
  chaosCaseId: SCENARIOS.chaos_suite.cases[0].id,
  chaosPrivacyIndex: 0,
  frameIndex: 0,
  playing: false,
  playSpeed: 1,
  timerId: null,
  showBoundaries: false,
  payloadExpanded: false,
  localWeights: null,
  eliminatedIds: new Set(),
  recomputeCount: 0,
  lastLatencyMs: 0,
  lastActionPayload: null,
  surfaceRenderSignature: "",
  replayState: null,
};

const dom = {
  scenarioSwitcher: document.getElementById("scenario-switcher"),
  toggleBoundariesBtn: document.getElementById("toggle-boundaries-btn"),
  themeToggleBtn: document.getElementById("theme-toggle-btn"),
  themeIcon: document.getElementById("theme-icon"),
  themeLabel: document.getElementById("theme-label"),
  privacyShieldMeta: document.getElementById("privacy-shield-meta"),
  togglePayloadBtn: document.getElementById("toggle-payload-btn"),
  privacyPayloadDrawer: document.getElementById("privacy-payload-drawer"),
  privacyPayloadJson: document.getElementById("privacy-payload-json"),
  copyPayloadBtn: document.getElementById("copy-payload-btn"),
  chaosCaseBar: document.getElementById("chaos-case-bar"),
  frameCounter: document.getElementById("frame-counter"),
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
  currentEventBadge: document.getElementById("current-event-badge"),
  currentFrameJson: document.getElementById("current-frame-json"),
  copyFrameBtn: document.getElementById("copy-frame-btn"),
  surfaceStatusDot: document.getElementById("surface-status-dot"),
  scenarioTitle: document.getElementById("scenario-title"),
  surfaceMetaPill: document.getElementById("surface-meta-pill"),
  scenarioDesc: document.getElementById("scenario-desc"),
  telemetryLatency: document.getElementById("telemetry-latency"),
  telemetryCount: document.getElementById("telemetry-count"),
  hostChromeRegion: document.getElementById("host-chrome-region"),
  a2uiSurfaceRoot: document.getElementById("a2ui-surface-root"),
  hostBottomRegion: document.getElementById("host-bottom-region"),
  actionLogCard: document.getElementById("action-log-card"),
  actionLogJson: document.getElementById("action-log-json"),
  clearActionLogBtn: document.getElementById("clear-action-log-btn"),
  chaosPrivacyCard: document.getElementById("chaos-privacy-card"),
  privacyCaseTabs: document.getElementById("privacy-case-tabs"),
  privacyCaseResult: document.getElementById("privacy-case-result"),
  destructiveModal: document.getElementById("destructive-modal"),
  modalDesc: document.getElementById("modal-desc"),
  modalItems: document.getElementById("modal-items"),
  modalCancelBtn: document.getElementById("modal-cancel-btn"),
  modalConfirmBtn: document.getElementById("modal-confirm-btn"),
  toast: document.getElementById("toast"),
};

let toastTimer = null;

function showToast(message) {
  dom.toast.textContent = message;
  dom.toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    dom.toast.hidden = true;
  }, 2400);
}

function escapeHtml(str) {
  return String(str)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function highlightJson(obj) {
  const json = JSON.stringify(obj, null, 2);
  const escaped = escapeHtml(json);
  return escaped.replace(
    /(&quot;(?:\\u[a-zA-Z0-9]{4}|\\[^u]|[^\\&]|&(?!quot;))*&quot;(\s*:)?|\b(?:true|false|null)\b|-?\d+(?:\.\d*)?(?:[eE][+-]?\d+)?)/g,
    (match) => {
      let cls = "json-number";
      if (match.startsWith("&quot;")) {
        cls = match.endsWith(":") ? "json-key" : "json-string";
      } else if (match === "true" || match === "false") {
        cls = "json-boolean";
      } else if (match === "null") {
        cls = "json-null";
      }
      return `<span class="${cls}">${match}</span>`;
    },
  );
}

function getActiveScenario() {
  return SCENARIOS[appState.scenarioId];
}

function getActiveEvents() {
  const sc = getActiveScenario();
  if (sc.kind === "chaos") {
    const found = sc.cases.find((c) => c.id === appState.chaosCaseId) ?? sc.cases[0];
    return found.events;
  }
  return sc.events;
}

function getActiveChaosCase() {
  const sc = getActiveScenario();
  if (sc.kind !== "chaos") return null;
  return sc.cases.find((c) => c.id === appState.chaosCaseId) ?? sc.cases[0];
}

function stopPlayback() {
  if (appState.timerId !== null) {
    clearInterval(appState.timerId);
    appState.timerId = null;
  }
  appState.playing = false;
  updatePlaybackButtons();
}

function startPlayback() {
  const events = getActiveEvents();
  if (events.length === 0) return;
  if (appState.frameIndex >= events.length - 1) {
    appState.frameIndex = 0;
    syncAndRender(true);
  }
  appState.playing = true;
  updatePlaybackButtons();
  const intervalMs = appState.playSpeed === 2 ? 320 : 680;
  appState.timerId = setInterval(() => {
    const evs = getActiveEvents();
    if (appState.frameIndex < evs.length - 1) {
      appState.frameIndex += 1;
      syncAndRender(false);
    } else {
      stopPlayback();
    }
  }, intervalMs);
}

function renderThemeControl() {
  const current = document.documentElement.getAttribute("data-theme") || "dark";
  const nextLabel = current === "dark" ? "浅色" : "暗色";
  dom.themeLabel.textContent = nextLabel;
  dom.themeIcon.innerHTML =
    current === "dark"
      ? `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32 1.41 1.41M2 12h2m16 0h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41"/></svg>`
      : `<svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/></svg>`;
}

function updatePlaybackButtons() {
  const events = getActiveEvents();
  dom.playLabel.textContent = appState.playing ? "暂停" : "播放";
  dom.playIcon.innerHTML = appState.playing
    ? `<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>`
    : `<svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor"><path d="M6 4l15 8-15 8V4z"/></svg>`;
  dom.btnPrev.disabled = appState.frameIndex <= 0;
  dom.btnStep.disabled = appState.frameIndex >= events.length - 1;
  dom.btnSpeed.textContent = `${appState.playSpeed}x`;
}

function renderScenarioSwitcher() {
  dom.scenarioSwitcher.innerHTML = SCENARIO_ORDER.map((id) => {
    const sc = SCENARIOS[id];
    const active = id === appState.scenarioId ? "active" : "";
    const chaosCls = sc.kind === "chaos" ? "chaos" : "";
    return `
      <button type="button" class="scenario-tab ${chaosCls} ${active}" data-scenario="${id}">
        <span class="tab-dot"></span>
        <span>${escapeHtml(sc.tabLabel)}</span>
      </button>
    `;
  }).join("");
}

function renderPrivacyShield() {
  const sc = getActiveScenario();
  const payload = sc.outboundPayload;
  const audit = evaluatePrivacyPayload(payload);
  const bytes = utf8ByteLength(JSON.stringify(payload));
  dom.privacyShieldMeta.textContent = `脱敏结构化载荷 ${bytes} Bytes · ${audit.itemCount} 项不透明 asset:// Token · userConfirmedRedaction: true`;
  dom.privacyPayloadJson.innerHTML = highlightJson(payload);
  dom.privacyPayloadDrawer.hidden = !appState.payloadExpanded;
  dom.togglePayloadBtn.setAttribute("aria-expanded", String(appState.payloadExpanded));
  dom.togglePayloadBtn.textContent = appState.payloadExpanded ? "收起脱敏请求体" : "查看脱敏请求体";
}

function renderChaosCaseBar() {
  const sc = getActiveScenario();
  if (sc.kind !== "chaos") {
    dom.chaosCaseBar.hidden = true;
    dom.chaosPrivacyCard.hidden = true;
    return;
  }
  dom.chaosCaseBar.hidden = false;
  dom.chaosPrivacyCard.hidden = false;
  dom.chaosCaseBar.innerHTML = sc.cases
    .map((c) => {
      const active = c.id === appState.chaosCaseId ? "active" : "";
      return `<button type="button" class="chaos-chip ${active}" data-chaos-case="${escapeHtml(c.id)}">${escapeHtml(c.shortLabel)}</button>`;
    })
    .join("");
}

function renderChaosPrivacyTester() {
  const sc = getActiveScenario();
  if (sc.kind !== "chaos") return;

  const list = sc.privacyViolations;
  const labels = {
    reject_base64_image_smuggling: "Base64 原图偷渡",
    reject_unredacted_raw_ocr_field: "未脱敏 rawOcrText",
    reject_non_opaque_asset_token: "file:// 真实路径泄露",
    reject_unconfirmed_redaction: "未确认脱敏标志",
  };

  dom.privacyCaseTabs.innerHTML = list
    .map((item, idx) => {
      const active = idx === appState.chaosPrivacyIndex ? "active" : "";
      return `<button type="button" class="chaos-chip ${active}" data-privacy-idx="${idx}">${escapeHtml(labels[item.name] ?? item.name)}</button>`;
    })
    .join("");

  const activeItem = list[appState.chaosPrivacyIndex] ?? list[0];
  const verdict = evaluatePrivacyPayload(activeItem.payload);

  dom.privacyCaseResult.innerHTML = `
    <div class="privacy-verdict-banner">
      <strong>拦截结果：${escapeHtml(verdict.code)}（Raw Pixels Uploaded: 0 Bytes · 载荷 ${verdict.payloadBytes} B）</strong>
      <span>${escapeHtml(verdict.title)} — ${escapeHtml(verdict.explanation)}</span>
    </div>
    <pre class="code-block compact-json">${highlightJson(activeItem.payload)}</pre>
  `;
}

function formatOffsetMs(baseTs, curTs) {
  const a = Date.parse(baseTs);
  const b = Date.parse(curTs);
  if (!Number.isFinite(a) || !Number.isFinite(b)) return "";
  const delta = Math.max(0, b - a);
  return delta < 1000 ? `+${delta}ms` : `+${(delta / 1000).toFixed(2)}s`;
}

function renderTimeline(replay) {
  const events = getActiveEvents();
  const baseTs = events[0]?.timestamp;
  const total = events.length;
  const displayIdx = Math.max(0, Math.min(appState.frameIndex, total - 1));

  dom.frameCounter.textContent = `Frame ${displayIdx + 1} / ${total}`;
  dom.timelineProgress.style.width = total > 0 ? `${((displayIdx + 1) / total) * 100}%` : "0%";

  dom.timelineList.innerHTML = replay.frameSummaries
    .map((fs, idx) => {
      const isActive = idx === displayIdx;
      const isFuture = idx > displayIdx;
      const hasViolation = Boolean(fs.violation);
      const cls = [
        "timeline-item",
        isActive ? "active" : "",
        isFuture ? "future" : "",
        hasViolation && !isFuture ? "violation" : "",
      ]
        .filter(Boolean)
        .join(" ");

      const violationBadge = hasViolation
        ? `<span class="event-pill tone-danger">BLOCKED · ${escapeHtml(fs.violation.code)}</span>`
        : "";

      return `
        <button
          type="button"
          class="${cls}"
          data-frame-index="${idx}"
          role="option"
          aria-selected="${isActive}"
        >
          <span class="seq-badge">#${escapeHtml(fs.seq)}</span>
          <span class="timeline-item-main">
            <span class="event-badge-row">
              <span class="event-pill tone-${escapeHtml(fs.tone)}">${escapeHtml(fs.badge)}</span>
              ${violationBadge}
            </span>
            <span class="timeline-summary">${escapeHtml(fs.summary)}</span>
          </span>
          <span class="timeline-offset">${escapeHtml(formatOffsetMs(baseTs, fs.timestamp))}</span>
        </button>
      `;
    })
    .join("");

  const curEvent = events[displayIdx];
  const curSummary = replay.frameSummaries[displayIdx];
  dom.currentEventBadge.textContent = curSummary ? curSummary.badge : "NONE";
  dom.currentFrameJson.innerHTML = curEvent ? highlightJson(curEvent) : "{}";

  const activeEl = dom.timelineList.querySelector(".timeline-item.active");
  if (activeEl) {
    activeEl.scrollIntoView({ block: "nearest" });
  }
}

function getEffectiveWeights(replay) {
  const defaultWeights = replay.dataModel?.weights ?? {};
  if (!appState.localWeights) {
    return { ...defaultWeights };
  }
  return { ...defaultWeights, ...appState.localWeights };
}

function getEffectiveItems(replay) {
  const baseItems = Array.isArray(replay.dataModel?.items) ? replay.dataModel.items : [];
  return baseItems.map((it) => ({
    ...it,
    eliminated: Boolean(it.eliminated) || appState.eliminatedIds.has(it.id),
  }));
}

function computeLocalRanking(replay) {
  const scoring = replay.dataModel?.scoring;
  const items = getEffectiveItems(replay);
  if (!scoring || !Array.isArray(scoring.dimensions) || items.length === 0) {
    return { ranked: [], items, weights: {}, latencyMs: 0 };
  }
  const weights = getEffectiveWeights(replay);
  const t0 = performance.now();
  const ranked = rankItems(items, scoring, weights);
  const latencyMs = Math.max(0.01, performance.now() - t0);
  return { ranked, items, weights, latencyMs };
}

function updateTelemetry(latencyMs, increment = false) {
  appState.lastLatencyMs = latencyMs;
  if (increment) appState.recomputeCount += 1;
  dom.telemetryLatency.textContent = `${latencyMs.toFixed(2)} ms`;
  dom.telemetryCount.textContent = String(appState.recomputeCount);
}

function buildPhotoPreviewSvg(item) {
  const id = item.id || "";
  if (id === "shot_1") {
    return `<svg viewBox="0 0 240 120" xmlns="http://www.w3.org/2000/svg">
      <defs><linearGradient id="g1" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#f59e0b"/><stop offset="55%" stop-color="#7c2d12"/><stop offset="100%" stop-color="#18181b"/></linearGradient></defs>
      <rect width="240" height="120" fill="url(#g1)"/>
      <circle cx="184" cy="36" r="24" fill="#fef3c7" opacity="0.88"/>
      <path d="M0 95 L56 42 L95 42 L95 120 L0 120 Z" fill="#09090b" opacity="0.72"/>
      <path d="M138 120 L158 58 L240 78 L240 120 Z" fill="#09090b" opacity="0.62"/>
      <line x1="95" y1="54" x2="158" y2="66" stroke="#fde68a" stroke-width="1.5" opacity="0.7"/>
    </svg>`;
  }
  if (id === "shot_2") {
    return `<svg viewBox="0 0 240 120" xmlns="http://www.w3.org/2000/svg">
      <defs><linearGradient id="g2" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#a16207"/><stop offset="100%" stop-color="#27272a"/></linearGradient></defs>
      <rect width="240" height="120" fill="url(#g2)"/>
      <g opacity="0.45" transform="translate(-8,0)"><path d="M0 95 L56 42 L95 42 L95 120 L0 120 Z" fill="#09090b"/></g>
      <g opacity="0.45" transform="translate(8,2)"><path d="M0 95 L56 42 L95 42 L95 120 L0 120 Z" fill="#09090b"/></g>
      <circle cx="176" cy="38" r="22" fill="#fef3c7" opacity="0.35"/>
      <circle cx="192" cy="40" r="22" fill="#fef3c7" opacity="0.35"/>
      <text x="14" y="108" fill="#fca5a5" font-size="10" font-family="monospace">MOTION BLUR · DUP</text>
    </svg>`;
  }
  if (id === "shot_3") {
    return `<svg viewBox="0 0 240 120" xmlns="http://www.w3.org/2000/svg">
      <defs><linearGradient id="g3" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#ffffff"/><stop offset="65%" stop-color="#e2e8f0"/><stop offset="100%" stop-color="#94a3b8"/></linearGradient></defs>
      <rect width="240" height="120" fill="url(#g3)"/>
      <circle cx="120" cy="40" r="46" fill="#ffffff" opacity="0.95"/>
      <rect x="24" y="76" width="192" height="28" rx="4" fill="#cbd5e1" opacity="0.7"/>
      <text x="14" y="108" fill="#b45309" font-size="10" font-family="monospace">HIGHLIGHT CLIPPED</text>
    </svg>`;
  }
  return `<svg viewBox="0 0 240 120" xmlns="http://www.w3.org/2000/svg">
    <defs><linearGradient id="g4" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#312e81"/><stop offset="55%" stop-color="#4338ca"/><stop offset="100%" stop-color="#0f172a"/></linearGradient></defs>
    <rect width="240" height="120" fill="url(#g4)"/>
    <rect x="34" y="18" width="172" height="84" rx="8" fill="#0f172a" stroke="#818cf8" stroke-width="1.5" opacity="0.85"/>
    <circle cx="96" cy="64" r="18" fill="#fbbf24" opacity="0.85"/>
    <rect x="132" y="42" width="52" height="44" rx="5" fill="#6366f1" opacity="0.55"/>
    <line x1="120" y1="18" x2="120" y2="102" stroke="#818cf8" stroke-width="1.2" opacity="0.5"/>
  </svg>`;
}

function formatAttributeChip(key, value, scoring) {
  const dim = scoring?.dimensions?.find((d) => d.key === key);
  const label = dim?.label ?? (key === "has_breakfast" ? "含早" : key === "exposure_ok" ? "曝光正常" : key);
  if (typeof value === "boolean") {
    return `${label}: ${value ? "是" : "否"}`;
  }
  if (typeof value === "number") {
    const formatted = value <= 1 && !dim?.unit ? `${Math.round(value * 100)}%` : `${value}${dim?.unit ?? ""}`;
    return `${label}: ${formatted}`;
  }
  return `${label}: ${value}`;
}

function recordUserAction(actionId, payload = {}) {
  const replay = appState.replayState;
  const action = {
    threadId: replay?.threadId ?? "thread_local",
    surfaceId: replay?.surfaceId ?? "surf_local",
    actionId,
    payload,
    timestamp: new Date().toISOString(),
  };
  appState.lastActionPayload = action;
  dom.actionLogCard.hidden = false;
  dom.actionLogJson.innerHTML = highlightJson(action);
}

function toggleEliminateItem(itemId) {
  if (appState.eliminatedIds.has(itemId)) {
    appState.eliminatedIds.delete(itemId);
    recordUserAction("restore_item", { itemId });
    showToast(`已恢复候选项 ${itemId}（本地重排完成）`);
  } else {
    appState.eliminatedIds.add(itemId);
    recordUserAction("eliminate_item", { itemId });
    showToast(`已淘汰 ${itemId}（仅发送精简 userAction，无 sendDataModel）`);
  }
  updateDynamicScoreViews(true);
}

function renderHostChrome(replay) {
  const chunks = [];
  if (replay.reasoningSteps.length > 0) {
    chunks.push(`
      <div class="host-chrome-box">
        <span class="layer-chip host">Host Chrome · ReasoningDrawer</span>
        <details class="reasoning-drawer" open>
          <summary>
            <span>端侧脱敏推理摘要 (${replay.reasoningSteps.length})</span>
            <span class="mono-pill">rollmorph.reasoning.v1</span>
          </summary>
          <div class="reasoning-body">
            ${replay.reasoningSteps.map((s) => `<div>${escapeHtml(s)}</div>`).join("")}
          </div>
        </details>
      </div>
    `);
  }

  if (replay.assistantText) {
    chunks.push(`
      <div class="host-chrome-box">
        <span class="layer-chip host">Host Chrome · Assistant Summary</span>
        <div class="assistant-bubble">${escapeHtml(replay.assistantText)}</div>
      </div>
    `);
  }

  dom.hostChromeRegion.innerHTML = chunks.join("");
}

function renderFallbackErrorCard(violation) {
  const sc = getActiveScenario();
  const nextCaseIdx =
    sc.kind === "chaos"
      ? (sc.cases.findIndex((c) => c.id === appState.chaosCaseId) + 1) % sc.cases.length
      : 0;

  dom.a2uiSurfaceRoot.innerHTML = `
    <div class="host-chrome-box">
      <span class="layer-chip host">Host Chrome · FallbackErrorCard（确定性安全网）</span>
      <div class="fallback-error-card" data-testid="fallback-error-card">
        <div class="fallback-head">
          <div class="fallback-icon" aria-hidden="true">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2">
              <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>
              <path d="M12 8v4m0 4h.01" stroke-linecap="round"/>
            </svg>
          </div>
          <div>
            <span class="mono-pill danger">${escapeHtml(violation.code)}</span>
            <h3 class="fallback-title">${escapeHtml(violation.title)}</h3>
            <p class="fallback-desc">${escapeHtml(violation.explanation)}</p>
          </div>
        </div>
        <div class="fallback-detail-box">
          <div>拦截位置：Frame #${violation.frameIndex + 1} (seq=${escapeHtml(violation.seq)})</div>
          <div>详细原因：${escapeHtml(violation.detail)}</div>
          ${
            violation.offendingComponent
              ? `<div>违规组件：${escapeHtml(violation.offendingComponent)}（不在 ${escapeHtml(CATALOG_SPEC.catalogId)} 白名单）</div>`
              : ""
          }
          <div>安全结果：已中止 Surface 渲染，零原图泄露，零白屏崩溃。</div>
        </div>
        <div class="fallback-actions">
          <button type="button" class="ctrl-btn primary" data-fallback-action="go-golden">
            返回正常比价决策台
          </button>
          ${
            sc.kind === "chaos"
              ? `<button type="button" class="ctrl-btn" data-fallback-action="next-chaos" data-next-idx="${nextCaseIdx}">测试下一个混沌用例</button>`
              : ""
          }
        </div>
      </div>
    </div>
  `;
}

function renderA2uiNode(nodeId, replay) {
  const node = replay.components[nodeId];
  if (!node) return "";

  const { compName, props, layer } = node;
  const layerLabel = `${layer === "domain" ? "Domain" : "Primitive"} · ${compName}`;
  const wrap = (inner) => `
    <div class="a2ui-node-wrap" data-node-id="${escapeHtml(nodeId)}" data-comp="${escapeHtml(compName)}">
      <span class="layer-chip ${layer}">${escapeHtml(layerLabel)}</span>
      ${inner}
    </div>
  `;

  switch (compName) {
    case "Stack": {
      const axis = props.axis === "horizontal" ? "horizontal" : "vertical";
      const spacing = Number.isFinite(props.spacing) ? props.spacing : 12;
      const childrenHtml = (props.children ?? [])
        .map((cid) => renderA2uiNode(cid, replay))
        .join("");
      return wrap(
        `<div class="a2ui-stack ${axis}" style="gap:${spacing}px">${childrenHtml}</div>`,
      );
    }

    case "Text": {
      const tone = props.tone ? `tone-${escapeHtml(props.tone)}` : "";
      const textVal =
        typeof props.text === "string" && props.text.startsWith("/")
          ? String(getByJsonPointer(replay.dataModel, props.text) ?? "")
          : String(props.text ?? "");
      return wrap(`<p class="a2ui-text ${tone}">${escapeHtml(textVal)}</p>`);
    }

    case "Metric": {
      const tone = props.tone ? `tone-${escapeHtml(props.tone)}` : "";
      return wrap(`
        <div class="a2ui-metric ${tone}" data-dynamic-metric="${escapeHtml(nodeId)}">
          <div>
            <div class="a2ui-metric-label">${escapeHtml(props.label ?? "")}</div>
            <div class="a2ui-metric-value" data-metric-value>—</div>
          </div>
          <span class="metric-score-pill" data-metric-score>—</span>
        </div>
      `);
    }

    case "Badge": {
      const sev = escapeHtml(props.severity ?? "info");
      return wrap(`
        <div class="a2ui-badge-box severity-${sev}">
          <span>●</span>
          <span>${escapeHtml(props.label ?? "")}</span>
        </div>
      `);
    }

    case "WeightSliderGroup": {
      const dims = getByJsonPointer(replay.dataModel, props.dimensionsPath) ?? [];
      const weights = getEffectiveWeights(replay);
      const slidersHtml = dims
        .map((dim) => {
          const val = Number(weights[dim.key] ?? dim.defaultWeight ?? 0);
          const dirLabel = dim.direction === "lower_is_better" ? "越低越好" : "越高越好";
          return `
            <label class="slider-row">
              <span class="slider-meta">
                <span class="slider-name">
                  <span>${escapeHtml(dim.label)}</span>
                  <span class="dir-hint">${dirLabel}</span>
                </span>
                <span class="slider-pct" data-weight-pct="${escapeHtml(dim.key)}">0%</span>
              </span>
              <input
                type="range"
                class="weight-range"
                min="0"
                max="1"
                step="0.01"
                value="${val}"
                data-weight-key="${escapeHtml(dim.key)}"
                aria-label="${escapeHtml(dim.label)}权重"
              />
            </label>
          `;
        })
        .join("");

      return wrap(`
        <div class="a2ui-card">
          <div class="a2ui-card-head">
            <span class="a2ui-card-title">${escapeHtml(props.title ?? "权重调节")}</span>
            <button type="button" class="mini-btn" data-reset-weights="true">重置默认权重</button>
          </div>
          <div class="slider-grid">${slidersHtml}</div>
        </div>
      `);
    }

    case "Chart": {
      return wrap(`
        <div class="a2ui-card">
          <div class="a2ui-card-head">
            <span class="a2ui-card-title">${escapeHtml(props.title ?? "综合得分对比")}</span>
            <span class="mono-pill">min_max · weighted_sum</span>
          </div>
          <div class="chart-bars" data-dynamic-chart="${escapeHtml(nodeId)}" data-max-items="${Number(props.maxItems ?? 6)}"></div>
        </div>
      `);
    }

    case "LocalAssetGrid": {
      const suggested = replay.dataModel?.selection?.eliminatedIds ?? [];
      return wrap(`
        <div class="a2ui-card">
          <div class="a2ui-card-head">
            <span class="a2ui-card-title">本地相册网格（不透明 Token 直连 · 0 字节原图上传）</span>
            ${
              suggested.length > 0
                ? `<button type="button" class="mini-btn" data-apply-suggested="true">采纳建议淘汰 (${suggested.length})</button>`
                : ""
            }
          </div>
          <div class="asset-grid" data-dynamic-asset-grid="${escapeHtml(nodeId)}"></div>
        </div>
      `);
    }

    case "RankedSwipeList": {
      const emptyHint = escapeHtml(props.emptyHint ?? "全部已淘汰，可点击撤销恢复");
      return wrap(`
        <div class="ranked-list" data-dynamic-ranked-list="${escapeHtml(nodeId)}" data-empty-hint="${emptyHint}"></div>
      `);
    }

    case "ButtonBar": {
      const align = props.alignment === "trailing" ? "align-trailing" : "";
      const buttons = (props.actions ?? [])
        .map((act, idx) => {
          const isPrimary = idx === 0 ? "primary" : "";
          return `
            <button
              type="button"
              class="ctrl-btn ${isPrimary}"
              data-a2ui-action="${escapeHtml(act.actionId)}"
              data-a2ui-payload="${escapeHtml(JSON.stringify(act.payload ?? {}))}"
            >
              ${escapeHtml(act.label)}
            </button>
          `;
        })
        .join("");
      return wrap(`<div class="button-bar ${align}">${buttons}</div>`);
    }

    default:
      return "";
  }
}

function renderHostBottomBar(replay, items) {
  const hasPhotoGrid = Object.values(replay.components).some(
    (c) => c.compName === "LocalAssetGrid",
  );
  const eliminatedItems = items.filter((it) => it.eliminated);
  if (!hasPhotoGrid || eliminatedItems.length === 0) {
    dom.hostBottomRegion.innerHTML = "";
    return;
  }

  dom.hostBottomRegion.innerHTML = `
    <div class="host-chrome-box">
      <span class="layer-chip host">Host Chrome · Destructive Action Bar</span>
      <div class="host-confirm-strip">
        <div class="host-confirm-copy">
          <strong>待清理队列：已标记 ${eliminatedItems.length} 张照片</strong>
          <span>仅客户端宿主外壳可唤起删除确认弹窗，大模型无权越界触发。</span>
        </div>
        <button type="button" class="ctrl-btn danger" id="open-host-confirm-btn">
          宿主二次确认移入最近删除
        </button>
      </div>
    </div>
  `;
}

function updateDynamicScoreViews(incrementTelemetry = false) {
  const replay = appState.replayState;
  if (!replay || !replay.beginRendered || replay.status === "blocked") return;

  const { ranked, items, weights, latencyMs } = computeLocalRanking(replay);
  updateTelemetry(latencyMs, incrementTelemetry);

  const scoring = replay.dataModel?.scoring;
  const dims = scoring?.dimensions ?? [];
  const totalWeight = dims.reduce((acc, d) => acc + Math.max(0, Number(weights[d.key] ?? 0)), 0);

  // Update normalized percentage labels on sliders
  for (const dim of dims) {
    const pctEl = dom.a2uiSurfaceRoot.querySelector(`[data-weight-pct="${dim.key}"]`);
    if (pctEl) {
      const raw = Math.max(0, Number(weights[dim.key] ?? 0));
      const pct = totalWeight > 0 ? Math.round((raw / totalWeight) * 100) : 0;
      pctEl.textContent = `${pct}%`;
    }
  }

  const activeRanked = ranked.filter((r) => !r.eliminated && !r.filteredOut);
  const top = activeRanked[0] ?? null;

  // Update Metric nodes
  for (const metricEl of dom.a2uiSurfaceRoot.querySelectorAll("[data-dynamic-metric]")) {
    const valEl = metricEl.querySelector("[data-metric-value]");
    const scoreEl = metricEl.querySelector("[data-metric-score]");
    if (valEl) valEl.textContent = top ? top.label : "暂无候选（已全部淘汰）";
    if (scoreEl) scoreEl.textContent = top ? `${top.score.toFixed(1)} 分` : "—";
  }

  // Update Chart nodes
  for (const chartEl of dom.a2uiSurfaceRoot.querySelectorAll("[data-dynamic-chart]")) {
    const maxItems = Number(chartEl.getAttribute("data-max-items") || 6);
    const slice = ranked.slice(0, maxItems);
    chartEl.innerHTML = slice
      .map((entry, idx) => {
        const isTop = idx === 0 && !entry.eliminated && !entry.filteredOut;
        const pct = entry.eliminated || entry.filteredOut ? 0 : Math.max(4, Math.min(100, entry.score));
        const scoreLabel = entry.eliminated ? "已淘汰" : `${entry.score.toFixed(1)}`;
        return `
          <div class="chart-row ${isTop ? "top1" : ""} ${entry.eliminated ? "eliminated" : ""}">
            <span class="chart-label" title="${escapeHtml(entry.label)}">${escapeHtml(entry.label)}</span>
            <div class="chart-track">
              <div class="chart-fill" style="width:${pct}%"></div>
            </div>
            <span class="chart-score">${scoreLabel}</span>
          </div>
        `;
      })
      .join("");
  }

  const itemById = new Map(items.map((it) => [it.id, it]));
  const scoreById = new Map(ranked.map((r) => [r.id, r]));
  const suggestedEliminate = new Set(replay.dataModel?.selection?.eliminatedIds ?? []);

  // Update LocalAssetGrid nodes
  for (const gridEl of dom.a2uiSurfaceRoot.querySelectorAll("[data-dynamic-asset-grid]")) {
    gridEl.innerHTML = items
      .map((it) => {
        const scored = scoreById.get(it.id);
        const stateText = it.eliminated
          ? "待清理"
          : suggestedEliminate.has(it.id)
            ? "建议淘汰"
            : "保留";
        const scoreText =
          scored && !it.eliminated ? `${scored.score.toFixed(1)} 分` : "已标记淘汰";
        const isSuggested = !it.eliminated && suggestedEliminate.has(it.id);
        return `
          <button
            type="button"
            class="asset-tile ${it.eliminated ? "eliminated" : ""} ${isSuggested ? "suggested" : ""}"
            data-toggle-eliminate="${escapeHtml(it.id)}"
          >
            <div class="asset-thumb">
              ${buildPhotoPreviewSvg(it)}
              <span class="asset-state-pill">${stateText}</span>
              <span class="asset-quality-pill">${scoreText}</span>
            </div>
            <div class="asset-tile-meta">
              <div class="asset-tile-label">${escapeHtml(it.label)}</div>
              <div class="asset-token-code">${escapeHtml(it.assetToken)}</div>
            </div>
          </button>
        `;
      })
      .join("");
  }

  // Update RankedSwipeList nodes
  for (const listEl of dom.a2uiSurfaceRoot.querySelectorAll("[data-dynamic-ranked-list]")) {
    const emptyHint = listEl.getAttribute("data-empty-hint") || "全部已淘汰";
    if (activeRanked.length === 0 && ranked.length > 0) {
      const eliminatedCards = ranked
        .map((entry) => renderRankedCard(entry, itemById.get(entry.id), -1, scoring, suggestedEliminate))
        .join("");
      listEl.innerHTML = `
        <div class="empty-hint">
          <span>${escapeHtml(emptyHint)}</span>
          <button type="button" class="ctrl-btn primary" data-restore-all="true">一键恢复全部候选项</button>
        </div>
        ${eliminatedCards}
      `;
    } else {
      let activeRank = 0;
      listEl.innerHTML = ranked
        .map((entry) => {
          const rankNum = entry.eliminated || entry.filteredOut ? -1 : ++activeRank;
          return renderRankedCard(entry, itemById.get(entry.id), rankNum, scoring, suggestedEliminate);
        })
        .join("");
    }
  }

  renderHostBottomBar(replay, items);
}

function renderRankedCard(entry, source, rankNum, scoring, suggestedEliminate) {
  if (!source) return "";
  const isTop = rankNum === 1;
  const attrs = Object.entries(source.attributes ?? {})
    .map(([k, v]) => `<span class="attr-chip">${escapeHtml(formatAttributeChip(k, v, scoring))}</span>`)
    .join("");
  const risks = (source.riskNotes ?? [])
    .map((r) => `<span class="risk-chip">⚠ ${escapeHtml(r)}</span>`)
    .join("");
  const suggestTag =
    !entry.eliminated && suggestedEliminate.has(source.id)
      ? `<span class="risk-chip">模型建议左滑淘汰</span>`
      : "";

  return `
    <div class="ranked-card ${isTop ? "top1" : ""} ${entry.eliminated ? "eliminated" : ""}" data-item-id="${escapeHtml(source.id)}">
      <div class="ranked-card-top">
        <div class="ranked-title-cluster">
          <span class="rank-num">${rankNum > 0 ? `#${rankNum}` : "×"}</span>
          <div>
            <div class="ranked-name">${escapeHtml(source.label)}</div>
            <div class="ranked-token">${escapeHtml(source.assetToken)}</div>
          </div>
        </div>
        <div class="ranked-right-cluster">
          <span class="score-readout">${entry.eliminated ? "已淘汰" : `${entry.score.toFixed(1)}`}</span>
          <button
            type="button"
            class="mini-btn"
            data-toggle-eliminate="${escapeHtml(source.id)}"
          >
            ${entry.eliminated ? "撤销恢复" : "淘汰"}
          </button>
        </div>
      </div>
      <div class="attr-chips">${attrs}</div>
      ${risks || suggestTag ? `<div class="risk-chips">${risks}${suggestTag}</div>` : ""}
    </div>
  `;
}

function renderPreviewStage(replay, forceRebuildSurface) {
  const sc = getActiveScenario();
  const chaosCase = getActiveChaosCase();
  dom.scenarioTitle.textContent = chaosCase ? `混沌测试 · ${chaosCase.title}` : sc.tabLabel;
  dom.scenarioDesc.textContent = chaosCase ? chaosCase.subtitle : sc.description;
  dom.surfaceMetaPill.textContent = replay.surfaceId
    ? `${replay.surfaceId} · ${replay.catalogId ?? CATALOG_SPEC.catalogId}`
    : CATALOG_SPEC.catalogId;

  dom.surfaceStatusDot.className = "status-dot";
  if (replay.status === "blocked") dom.surfaceStatusDot.classList.add("blocked");
  else if (!replay.beginRendered) dom.surfaceStatusDot.classList.add("streaming");

  renderHostChrome(replay);

  if (replay.status === "blocked" && replay.violations.length > 0) {
    appState.surfaceRenderSignature = "blocked:" + replay.violations[0].code;
    renderFallbackErrorCard(replay.violations[0]);
    dom.hostBottomRegion.innerHTML = "";
    return;
  }

  if (!replay.beginRendered) {
    appState.surfaceRenderSignature = "streaming:" + replay.frameIndex;
    const loadedPaths = Object.keys(replay.dataModel).map((k) => `/${k}`);
    const compCount = Object.keys(replay.components).length;
    dom.a2uiSurfaceRoot.innerHTML = `
      <div class="streaming-placeholder">
        <strong>正在等待 A2UI 1.0 beginRendering 指令…</strong>
        <p>
          当前停留在 Frame ${replay.frameIndex + 1} / ${replay.totalFrames}。
          AG-UI 事件流先下发数据模型与扁平组件表，待 <code>beginRendering</code> 校验通过后一次性挂载渲染，避免半残界面闪烁。
        </p>
        <div class="staged-chips">
          <span class="mono-pill">已加载数据路径：${loadedPaths.length ? loadedPaths.join(", ") : "无"}</span>
          <span class="mono-pill">已注册组件节点：${compCount}</span>
        </div>
        <button type="button" class="ctrl-btn primary" data-jump-ready="true">一步跳至渲染就绪态</button>
      </div>
    `;
    dom.hostBottomRegion.innerHTML = "";
    return;
  }

  const nextSig = `${appState.scenarioId}:${replay.surfaceId}:${replay.rootId}:${Object.keys(replay.components).join(",")}`;
  if (forceRebuildSurface || appState.surfaceRenderSignature !== nextSig) {
    appState.surfaceRenderSignature = nextSig;
    dom.a2uiSurfaceRoot.innerHTML = renderA2uiNode(replay.rootId, replay);
  }

  updateDynamicScoreViews(false);
}

function syncAndRender(forceRebuildSurface = false) {
  const events = getActiveEvents();
  const replay = replaySessionToFrame(events, appState.frameIndex, CATALOG_SPEC);
  appState.replayState = replay;

  renderScenarioSwitcher();
  renderPrivacyShield();
  renderChaosCaseBar();
  renderChaosPrivacyTester();
  renderTimeline(replay);
  renderPreviewStage(replay, forceRebuildSurface);
  updatePlaybackButtons();
}

function switchScenario(scenarioId) {
  stopPlayback();
  appState.scenarioId = scenarioId;
  appState.localWeights = null;
  appState.eliminatedIds = new Set();
  appState.recomputeCount = 0;
  appState.lastActionPayload = null;
  dom.actionLogCard.hidden = true;
  const events = getActiveEvents();
  appState.frameIndex = Math.max(0, events.length - 1);
  syncAndRender(true);
}

function switchChaosCase(caseId) {
  stopPlayback();
  appState.chaosCaseId = caseId;
  const events = getActiveEvents();
  appState.frameIndex = Math.max(0, events.length - 1);
  syncAndRender(true);
}

function openDestructiveConfirmModal() {
  const replay = appState.replayState;
  if (!replay) return;
  const eliminatedItems = getEffectiveItems(replay).filter((it) => it.eliminated);
  dom.modalDesc.textContent = `宿主原生相册桥接将通过本地 PHAsset 映射把以下 ${eliminatedItems.length} 张照片移入系统「最近删除」（30 天内可恢复），服务端始终 0 字节原图接触。`;
  dom.modalItems.innerHTML = eliminatedItems
    .map(
      (it) => `
      <div class="modal-item-row">
        <span>${escapeHtml(it.label)}</span>
        <span class="mono">${escapeHtml(it.assetToken)}</span>
      </div>`,
    )
    .join("");
  dom.destructiveModal.hidden = false;
}

function bindEvents() {
  dom.scenarioSwitcher.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-scenario]");
    if (!btn) return;
    switchScenario(btn.getAttribute("data-scenario"));
  });

  dom.chaosCaseBar.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-chaos-case]");
    if (!btn) return;
    switchChaosCase(btn.getAttribute("data-chaos-case"));
  });

  dom.privacyCaseTabs.addEventListener("click", (e) => {
    const btn = e.target.closest("[data-privacy-idx]");
    if (!btn) return;
    appState.chaosPrivacyIndex = Number(btn.getAttribute("data-privacy-idx"));
    renderChaosPrivacyTester();
  });

  dom.toggleBoundariesBtn.addEventListener("click", () => {
    appState.showBoundaries = !appState.showBoundaries;
    document.body.classList.toggle("show-boundaries", appState.showBoundaries);
    dom.toggleBoundariesBtn.setAttribute("aria-pressed", String(appState.showBoundaries));
  });

  dom.themeToggleBtn.addEventListener("click", () => {
    const cur = document.documentElement.getAttribute("data-theme") || "dark";
    const next = cur === "dark" ? "light" : "dark";
    document.documentElement.setAttribute("data-theme", next);
    try {
      localStorage.setItem("rollmorph-inspector-theme", next);
    } catch (_e) {
      // ignore storage failure in private mode
    }
    renderThemeControl();
  });

  dom.togglePayloadBtn.addEventListener("click", () => {
    appState.payloadExpanded = !appState.payloadExpanded;
    renderPrivacyShield();
  });

  dom.copyPayloadBtn.addEventListener("click", async () => {
    const payload = getActiveScenario().outboundPayload;
    try {
      await navigator.clipboard.writeText(JSON.stringify(payload, null, 2));
      showToast("已复制脱敏外发 JSON 载荷");
    } catch {
      showToast("剪贴板不可用，请手动选择复制");
    }
  });

  dom.copyFrameBtn.addEventListener("click", async () => {
    const ev = getActiveEvents()[appState.frameIndex];
    if (!ev) return;
    try {
      await navigator.clipboard.writeText(JSON.stringify(ev, null, 2));
      showToast(`已复制 Frame #${ev.seq} JSON`);
    } catch {
      showToast("剪贴板不可用，请手动选择复制");
    }
  });

  dom.btnPlay.addEventListener("click", () => {
    if (appState.playing) stopPlayback();
    else startPlayback();
  });

  dom.btnPrev.addEventListener("click", () => {
    stopPlayback();
    if (appState.frameIndex > 0) {
      appState.frameIndex -= 1;
      syncAndRender(false);
    }
  });

  dom.btnStep.addEventListener("click", () => {
    stopPlayback();
    const events = getActiveEvents();
    if (appState.frameIndex < events.length - 1) {
      appState.frameIndex += 1;
      syncAndRender(false);
    }
  });

  dom.btnReset.addEventListener("click", () => {
    stopPlayback();
    appState.frameIndex = 0;
    syncAndRender(true);
  });

  dom.btnEnd.addEventListener("click", () => {
    stopPlayback();
    const events = getActiveEvents();
    appState.frameIndex = Math.max(0, events.length - 1);
    syncAndRender(true);
  });

  dom.btnSpeed.addEventListener("click", () => {
    appState.playSpeed = appState.playSpeed === 1 ? 2 : 1;
    if (appState.playing) {
      stopPlayback();
      startPlayback();
    } else {
      updatePlaybackButtons();
    }
  });

  dom.timelineList.addEventListener("click", (e) => {
    const item = e.target.closest("[data-frame-index]");
    if (!item) return;
    stopPlayback();
    appState.frameIndex = Number(item.getAttribute("data-frame-index"));
    syncAndRender(false);
  });

  // 60fps weight slider live rescoring without DOM rebuild
  dom.a2uiSurfaceRoot.addEventListener("input", (e) => {
    const input = e.target.closest("input[data-weight-key]");
    if (!input) return;
    const key = input.getAttribute("data-weight-key");
    const replay = appState.replayState;
    if (!replay) return;
    if (!appState.localWeights) {
      appState.localWeights = { ...(replay.dataModel?.weights ?? {}) };
    }
    appState.localWeights[key] = Number(input.value);
    updateDynamicScoreViews(true);
  });

  dom.a2uiSurfaceRoot.addEventListener("click", async (e) => {
    const elimBtn = e.target.closest("[data-toggle-eliminate]");
    if (elimBtn) {
      toggleEliminateItem(elimBtn.getAttribute("data-toggle-eliminate"));
      return;
    }

    const resetWeightsBtn = e.target.closest("[data-reset-weights]");
    if (resetWeightsBtn) {
      appState.localWeights = null;
      const defaults = appState.replayState?.dataModel?.weights ?? {};
      for (const [k, v] of Object.entries(defaults)) {
        const slider = dom.a2uiSurfaceRoot.querySelector(`input[data-weight-key="${k}"]`);
        if (slider) slider.value = String(v);
      }
      updateDynamicScoreViews(true);
      showToast("已恢复模型默认权重");
      return;
    }

    const restoreAllBtn = e.target.closest("[data-restore-all]");
    if (restoreAllBtn) {
      appState.eliminatedIds.clear();
      recordUserAction("restore_item", { itemId: "all" });
      updateDynamicScoreViews(true);
      showToast("已恢复全部候选项");
      return;
    }

    const suggestedBtn = e.target.closest("[data-apply-suggested]");
    if (suggestedBtn) {
      const ids = appState.replayState?.dataModel?.selection?.eliminatedIds ?? [];
      for (const id of ids) appState.eliminatedIds.add(id);
      recordUserAction("eliminate_item", { itemIds: ids });
      updateDynamicScoreViews(true);
      showToast(`已采纳建议淘汰 ${ids.join(", ")}`);
      return;
    }

    const jumpBtn = e.target.closest("[data-jump-ready]");
    if (jumpBtn) {
      stopPlayback();
      appState.frameIndex = Math.max(0, getActiveEvents().length - 1);
      syncAndRender(true);
      return;
    }

    const fallbackBtn = e.target.closest("[data-fallback-action]");
    if (fallbackBtn) {
      const act = fallbackBtn.getAttribute("data-fallback-action");
      if (act === "go-golden") {
        switchScenario("compare_hotels");
      } else if (act === "next-chaos") {
        const nextIdx = Number(fallbackBtn.getAttribute("data-next-idx") || 0);
        switchChaosCase(SCENARIOS.chaos_suite.cases[nextIdx].id);
      }
      return;
    }

    const a2uiActionBtn = e.target.closest("[data-a2ui-action]");
    if (a2uiActionBtn) {
      const actionId = a2uiActionBtn.getAttribute("data-a2ui-action");
      let payload = {};
      try {
        payload = JSON.parse(a2uiActionBtn.getAttribute("data-a2ui-payload") || "{}");
      } catch {
        payload = {};
      }
      recordUserAction(actionId, payload);

      if (payload.kind === "copy_summary" && appState.replayState) {
        const { ranked } = computeLocalRanking(appState.replayState);
        const lines = ranked
          .filter((r) => !r.eliminated)
          .map((r, i) => `${i + 1}. ${r.label}（${r.score.toFixed(1)} 分）`);
        const summary = `RollMorph 端侧比价结论（原图 0 字节外发）：\n${lines.join("\n")}`;
        try {
          await navigator.clipboard.writeText(summary);
          showToast("已复制实时排位结论到剪贴板");
        } catch {
          showToast("已生成上行 confirm_action 结论");
        }
      } else {
        showToast(`已触发精简上行 userAction: ${actionId}`);
      }
    }
  });

  dom.hostBottomRegion.addEventListener("click", (e) => {
    if (e.target.closest("#open-host-confirm-btn")) {
      openDestructiveConfirmModal();
    }
  });

  dom.modalCancelBtn.addEventListener("click", () => {
    dom.destructiveModal.hidden = true;
  });

  dom.modalConfirmBtn.addEventListener("click", () => {
    const ids = Array.from(appState.eliminatedIds);
    recordUserAction("confirm_action", { kind: "move_to_recently_deleted", itemIds: ids });
    dom.destructiveModal.hidden = true;
    showToast(`已模拟宿主二次确认：${ids.length} 张照片移入最近删除`);
  });

  dom.destructiveModal.addEventListener("click", (e) => {
    if (e.target === dom.destructiveModal) dom.destructiveModal.hidden = true;
  });

  dom.clearActionLogBtn.addEventListener("click", () => {
    appState.lastActionPayload = null;
    dom.actionLogCard.hidden = true;
  });

  window.addEventListener("keydown", (e) => {
    if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) return;
    if (e.code === "Space") {
      e.preventDefault();
      if (appState.playing) stopPlayback();
      else startPlayback();
    } else if (e.key === "ArrowRight") {
      stopPlayback();
      const events = getActiveEvents();
      if (appState.frameIndex < events.length - 1) {
        appState.frameIndex += 1;
        syncAndRender(false);
      }
    } else if (e.key === "ArrowLeft") {
      stopPlayback();
      if (appState.frameIndex > 0) {
        appState.frameIndex -= 1;
        syncAndRender(false);
      }
    } else if (e.key === "Escape" && !dom.destructiveModal.hidden) {
      dom.destructiveModal.hidden = true;
    }
  });
}

function init() {
  const params = new URLSearchParams(window.location.search);
  const qScenario = params.get("scenario");
  if (qScenario && Object.prototype.hasOwnProperty.call(SCENARIOS, qScenario)) {
    appState.scenarioId = qScenario;
  }
  const qChaos = params.get("chaos");
  if (qChaos && SCENARIOS.chaos_suite.cases.some((c) => c.id === qChaos)) {
    appState.chaosCaseId = qChaos;
  }
  if (params.get("boundaries") === "1") {
    appState.showBoundaries = true;
    document.body.classList.add("show-boundaries");
    dom.toggleBoundariesBtn.setAttribute("aria-pressed", "true");
  }
  renderThemeControl();
  bindEvents();
  const events = getActiveEvents();
  appState.frameIndex = Math.max(0, events.length - 1);
  syncAndRender(true);
}

init();
