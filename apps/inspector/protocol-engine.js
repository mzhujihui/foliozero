/**
 * FolioZero Client-Side AG-UI 1.0 × A2UI v1.0 Protocol Replay & Security Guard Engine
 * Pure ES Module with zero external dependencies — shared by browser Inspector UI and Node tests.
 */

const ALLOWED_AG_UI_TYPES = new Set([
  "RUN_STARTED",
  "RUN_FINISHED",
  "RUN_ERROR",
  "TEXT_MESSAGE_START",
  "TEXT_MESSAGE_CONTENT",
  "TEXT_MESSAGE_END",
  "STATE_SNAPSHOT",
  "STATE_DELTA",
  "CUSTOM",
]);

const ALLOWED_CUSTOM_NAMES = new Set([
  "foliozero.a2ui.v1",
  "foliozero.reasoning.v1",
]);

const ALLOWED_A2UI_ENVELOPES = new Set([
  "createSurface",
  "updateComponents",
  "updateDataModel",
  "deleteSurface",
]);

const LEGACY_A2UI_ENVELOPES = new Set([
  "beginRendering",
  "surfaceUpdate",
  "dataModelUpdate",
]);

const ALLOWED_JSON_PATCH_OPS = new Set([
  "add",
  "replace",
  "remove",
  "move",
  "copy",
  "test",
]);

const ALLOWED_UPSTREAM_ACTIONS = new Set([
  "lock_cover",
  "unlock_cover",
  "apply_manual_grade",
  "relayout_narrative",
  "grade_strategy",
  "cull_frame",
  "restore_frame",
  "stop_run",
  "undo_grade",
]);

const ALLOWED_ASSET_TOKEN = /^asset:\/\/[a-z0-9_-]+\/[a-z0-9_-]+$/;
const HEX_COLOR_RE = /^#[0-9A-Fa-f]{6}$/;
const ALLOWED_ORIENTATIONS = new Set(["portrait", "landscape", "square"]);
const ALLOWED_SCENE_CATEGORIES = new Set([
  "daylight",
  "golden_hour",
  "night_scene",
  "indoor",
  "portrait",
]);
const ALLOWED_NARRATIVE_STYLES = new Set([
  "editorial_classic",
  "minimal_whitespace",
  "cinematic_contact",
  "architectural_zine",
]);

const FORBIDDEN_BINARY_PATTERNS = [/data:image\//i, /;base64,/i, /^\/9j\//, /^iVBORw0KGgo/];
const FORBIDDEN_PII_TEXT_PATTERNS = [
  /(?<!\d)(?:\+?\d{1,3}[\s-]?)?1[3-9]\d[\s-]?\d{4}[\s-]?\d{4}(?!\d)/,
  /(?<!\d)(?:\+\d{1,3}[\s-]?)?\d{3}[\s-]\d{3,4}[\s-]\d{4}(?!\d)/,
  /(?<!\d)\d{10,15}(?!\d)/,
  /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/,
  /(?<!\d)\d{17}[\dXx](?!\d)/,
  /https?:\/\/\S+/i,
  /\bwww\.[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/i,
  /\b[A-Za-z0-9-]+\.(?:com|cn|net|org|io|dev|app|jp|co|me|gov|edu)(?:\/\S*)?\b/i,
];
const FORBIDDEN_GPS_TEXT_PATTERNS = [
  /(?<!\d)-?(?:[1-8]?\d(?:\.\d{3,})|90(?:\.0{3,}))\s*[,，/\s]\s*-?(?:1[0-7]\d(?:\.\d{3,})|[1-9]?\d(?:\.\d{3,})|180(?:\.0{3,}))(?!\d)/,
  /\d{1,3}°\s*\d{1,2}['′]/,
];
const FORBIDDEN_GPS_KEYS = new Set([
  "lat",
  "lng",
  "latitude",
  "longitude",
  "gps",
  "coordinates",
  "exactLocation",
]);
const FORBIDDEN_PII_KEYS = new Set(["phone", "email", "idNumber", "rawOcrText"]);
const FORBIDDEN_IMAGE_KEYS = new Set([
  "rawImage",
  "imageBytes",
  "imageBase64",
  "base64",
  "pixelBuffer",
]);

const ALLOWED_PAYLOAD_KEYS = new Set([
  "tripId",
  "userConfirmedAudit",
  "editorialGoal",
  "narrativeAnchor",
  "narrativeStyle",
  "frames",
]);
const ALLOWED_FRAME_KEYS = new Set([
  "assetToken",
  "aspectRatio",
  "orientation",
  "aestheticsScore",
  "sharpnessScore",
  "sceneCategory",
  "semanticTags",
  "dominantPalette",
  "saliencyBox",
  "clusterId",
  "isCulled",
  "cullReason",
  "relativeStopLabel",
  "capturedTimeBucket",
  "locked",
  "manualGrade",
  "toneProfile",
  "subjectCoverage",
  "containsPortrait",
  "ambientKeywords",
  "localCaption",
  "negativeSpaceZones",
  "supportsPersonMatte",
  "containsPet",
  "groupScale",
  "headroomRatio",
]);
const ALLOWED_SALIENCY_KEYS = new Set(["x", "y", "width", "height"]);
const ALLOWED_GRADE_KEYS = new Set(["tempDeltaK", "contrast", "fade", "grain", "exposureEv"]);
const ALLOWED_TONE_PROFILE_KEYS = new Set(["highlightRatio", "midtoneRatio", "shadowRatio", "keyMood"]);
const ALLOWED_KEY_MOODS = new Set(["high_key", "balanced", "low_key", "high_contrast"]);

export const ERROR_EXPLANATIONS = Object.freeze({
  FORBIDDEN_IMAGE_OR_RAW_CONTENT: {
    title: "已拦截原图 / Base64 数据偷渡",
    explanation:
      "零原图协议防火墙检测到 data:image 或 base64 二进制特征，FolioZero 永不上传原始像素，已当场拦截。",
  },
  FORBIDDEN_GPS_COORDINATES: {
    title: "已拦截原始 GPS 经纬度泄露",
    explanation:
      "外发载荷中出现原始经纬度或 gps 字段；FolioZero 仅允许相对站点标签（relativeStopLabel），严禁外发精确位置。",
  },
  FORBIDDEN_PII_OR_RAW_OCR: {
    title: "已拦截敏感个人隐私 / 原始 OCR 文本",
    explanation: "检测到 phone/email/idNumber/rawOcrText 敏感键，已阻止离开设备。",
  },
  INVALID_ASSET_TOKEN: {
    title: "已拦截非不透明图片路径",
    explanation:
      "assetToken 必须为不透明句柄 asset://<tripId>/<frameId>，严禁泄露本地文件系统路径或系统相册标识。",
  },
  AUDIT_NOT_CONFIRMED: {
    title: "已拦截未经用户审计确认的外发",
    explanation:
      "userConfirmedAudit 不为 true，必须在宿主 PrivacyAuditSheet 经用户确认外发摘要后才能发起网络请求。",
  },
  UNKNOWN_OR_FORBIDDEN_KEY: {
    title: "已拦截未白名单声明字段",
    explanation: "外发载荷包含 PrivacyPayload Schema 白名单之外的字段，防静默数据泄露。",
  },
  HOST_CHROME_FORBIDDEN_IN_CATALOG: {
    title: "已拦截宿主外壳越权伪造",
    explanation:
      "安全红线：模型企图输出由 App 宿主独占控制的暗房/隐私/删图外壳组件，渲染器拒绝挂载并降级至 FallbackErrorCard。",
  },
  UNKNOWN_A2UI_COMPONENT: {
    title: "已拦截未注册 A2UI 组件",
    explanation:
      "组件白名单门禁检测到未在 foliozero.editorial.v1 注册的组件（如任意 HTML / WebView），已当场阻断。",
  },
  SEQ_GAP_DETECTED: {
    title: "已拦截 AG-UI 事件跳号（丢帧）",
    explanation:
      "检测到事件流 seq 出现缺口（例如缺少第 2 帧），存在丢包或中间帧篡改风险，状态机已中止渲染并触发 FallbackErrorCard。",
  },
  NON_MONOTONIC_SEQ: {
    title: "已拦截非单调事件序列号",
    explanation: "AG-UI 事件流 seq 未严格连续递增，存在重放或乱序包风险，已中止渲染。",
  },
  MISSING_ROOT_COMPONENT: {
    title: "已拦截缺失显式根节点的 Surface",
    explanation:
      "createSurface 未提供有效的 rootComponentId 或对应节点未挂载，无法安全构建画册组件树，已触发 FallbackErrorCard。",
  },
  DANGLING_CHILD_REF: {
    title: "已拦截悬空子节点引用",
    explanation: "组件 children 引用了扁平组件表中不存在的子节点 ID，已触发 FallbackErrorCard。",
  },
  FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN: {
    title: "已拦截全量 sendDataModel 回传",
    explanation:
      "FolioZero 禁止在 createSurface 或上行 userAction 中开启/附带全量 dataModel 回传，避免协议膨胀与隐私暴露。",
  },
  LOCKED_FRAME_OVERWRITE_FORBIDDEN: {
    title: "已拦截越权覆盖已锁定封面 / 手调参数",
    explanation:
      "Patch-in-Place 保护门禁检测到模型企图替换用户锁定的封面主图或覆盖手调 manualGrade，已当场阻断并保护用户创作。",
  },
  LEGACY_A2UI_ENVELOPE_FORBIDDEN: {
    title: "已拦截废弃的旧版 A2UI 信封",
    explanation: "FolioZero 仅接受官方 A2UI v1.0 信封（createSurface / updateComponents / updateDataModel / deleteSurface）。",
  },
  CATALOG_ID_MISMATCH: {
    title: "Catalog 版本不匹配",
    explanation: "收到的 catalogId 与客户端支持的 foliozero.editorial.v1 不一致。",
  },
  MISSING_REQUIRED_PROP: {
    title: "已拦截残缺必需属性",
    explanation: "组件缺少 foliozero.editorial.v1 声明的必填字段，拒绝渲染半残节点。",
  },
});

export function utf8ByteLength(str) {
  return new TextEncoder().encode(str).length;
}

function scanTextForSensitiveContent(text, fieldLabel, errors) {
  for (const re of FORBIDDEN_BINARY_PATTERNS) {
    if (re.test(text)) {
      errors.push({ code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT", detail: fieldLabel });
      return;
    }
  }
  for (const re of FORBIDDEN_GPS_TEXT_PATTERNS) {
    if (re.test(text)) {
      errors.push({ code: "FORBIDDEN_GPS_COORDINATES", detail: fieldLabel });
      return;
    }
  }
  for (const re of FORBIDDEN_PII_TEXT_PATTERNS) {
    if (re.test(text)) {
      errors.push({ code: "FORBIDDEN_PII_OR_RAW_OCR", detail: fieldLabel });
      return;
    }
  }
}

function scanForbiddenRecursive(value, errors) {
  if (typeof value === "string") {
    for (const re of FORBIDDEN_BINARY_PATTERNS) {
      if (re.test(value)) {
        errors.push({
          code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT",
          detail: "Detected forbidden image/base64 binary signature",
        });
        return;
      }
    }
    return;
  }
  if (!value || typeof value !== "object") return;
  if (Array.isArray(value)) {
    for (const item of value) scanForbiddenRecursive(item, errors);
    return;
  }
  for (const [key, val] of Object.entries(value)) {
    if (FORBIDDEN_IMAGE_KEYS.has(key)) {
      errors.push({ code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT", detail: `forbidden key: ${key}` });
    } else if (FORBIDDEN_GPS_KEYS.has(key)) {
      errors.push({ code: "FORBIDDEN_GPS_COORDINATES", detail: `forbidden GPS key: ${key}` });
    } else if (FORBIDDEN_PII_KEYS.has(key)) {
      errors.push({ code: "FORBIDDEN_PII_OR_RAW_OCR", detail: `forbidden PII key: ${key}` });
    }
    scanForbiddenRecursive(val, errors);
  }
}

export function evaluatePrivacyPayload(payload) {
  let serialized = "{}";
  try {
    serialized = JSON.stringify(payload ?? {});
  } catch {
    return {
      passed: false,
      code: "INVALID_PAYLOAD_OBJECT",
      title: "非法 JSON 载荷",
      explanation: "载荷无法序列化。",
      rawImageBytes: 0,
      payloadBytes: 0,
      frameCount: 0,
      eligibleCount: 0,
      culledCount: 0,
      details: ["Unable to serialize payload"],
    };
  }

  const payloadBytes = utf8ByteLength(serialized);
  const errors = [];

  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    errors.push({ code: "INVALID_PAYLOAD_OBJECT", detail: "Payload must be a JSON object" });
  } else {
    scanForbiddenRecursive(payload, errors);

    for (const key of Object.keys(payload)) {
      if (!ALLOWED_PAYLOAD_KEYS.has(key)) {
        errors.push({ code: "UNKNOWN_OR_FORBIDDEN_KEY", detail: `root.${key}` });
      }
    }

    if (typeof payload.tripId !== "string" || !/^[a-z0-9_-]{3,40}$/.test(payload.tripId)) {
      errors.push({ code: "INVALID_TRIP_ID", detail: String(payload.tripId) });
    }

    if (payload.userConfirmedAudit !== true) {
      errors.push({
        code: "AUDIT_NOT_CONFIRMED",
        detail: "userConfirmedAudit must be true",
      });
    }

    if (
      payload.narrativeAnchor !== undefined &&
      (typeof payload.narrativeAnchor !== "string" || payload.narrativeAnchor.length > 64)
    ) {
      errors.push({ code: "INVALID_NARRATIVE_ANCHOR", detail: "root.narrativeAnchor" });
    } else if (typeof payload.narrativeAnchor === "string") {
      scanTextForSensitiveContent(payload.narrativeAnchor, "root.narrativeAnchor", errors);
    }

    if (
      payload.narrativeStyle !== undefined &&
      !ALLOWED_NARRATIVE_STYLES.has(payload.narrativeStyle)
    ) {
      errors.push({
        code: "INVALID_NARRATIVE_STYLE",
        detail: String(payload.narrativeStyle),
      });
    }

    if (!Array.isArray(payload.frames) || payload.frames.length < 1 || payload.frames.length > 60) {
      errors.push({
        code: "INVALID_FRAMES_COUNT",
        detail: "frames must contain between 1 and 60 entries",
      });
    } else {
      for (const [idx, frame] of payload.frames.entries()) {
        if (!frame || typeof frame !== "object" || Array.isArray(frame)) {
          errors.push({ code: "INVALID_FRAME_OBJECT", detail: `frames[${idx}]` });
          continue;
        }
        for (const k of Object.keys(frame)) {
          if (!ALLOWED_FRAME_KEYS.has(k)) {
            errors.push({ code: "UNKNOWN_OR_FORBIDDEN_KEY", detail: `frames[${idx}].${k}` });
          }
        }
        if (typeof frame.assetToken !== "string" || !ALLOWED_ASSET_TOKEN.test(frame.assetToken)) {
          errors.push({
            code: "INVALID_ASSET_TOKEN",
            detail: `frames[${idx}].assetToken=${String(frame.assetToken)}`,
          });
        }
        if (
          typeof frame.aspectRatio !== "number" ||
          !Number.isFinite(frame.aspectRatio) ||
          frame.aspectRatio <= 0 ||
          frame.aspectRatio > 10
        ) {
          errors.push({ code: "INVALID_ASPECT_RATIO", detail: `frames[${idx}].aspectRatio` });
        }
        if (!ALLOWED_ORIENTATIONS.has(frame.orientation)) {
          errors.push({ code: "INVALID_ORIENTATION", detail: `frames[${idx}].orientation` });
        }
        if (!ALLOWED_SCENE_CATEGORIES.has(frame.sceneCategory)) {
          errors.push({ code: "INVALID_SCENE_CATEGORY", detail: `frames[${idx}].sceneCategory` });
        }
        if (
          !Array.isArray(frame.dominantPalette) ||
          frame.dominantPalette.length < 1 ||
          frame.dominantPalette.length > 6 ||
          !frame.dominantPalette.every((hex) => typeof hex === "string" && HEX_COLOR_RE.test(hex))
        ) {
          errors.push({ code: "INVALID_DOMINANT_PALETTE", detail: `frames[${idx}].dominantPalette` });
        }
        if (!frame.saliencyBox || typeof frame.saliencyBox !== "object") {
          errors.push({ code: "INVALID_SALIENCY_BOX", detail: `frames[${idx}].saliencyBox` });
        } else {
          for (const sk of Object.keys(frame.saliencyBox)) {
            if (!ALLOWED_SALIENCY_KEYS.has(sk)) {
              errors.push({
                code: "UNKNOWN_OR_FORBIDDEN_KEY",
                detail: `frames[${idx}].saliencyBox.${sk}`,
              });
            }
          }
        }
        if (frame.manualGrade !== undefined) {
          const mg = frame.manualGrade;
          if (!mg || typeof mg !== "object" || Array.isArray(mg)) {
            errors.push({ code: "INVALID_MANUAL_GRADE", detail: `frames[${idx}].manualGrade` });
          } else {
            for (const gk of Object.keys(mg)) {
              if (!ALLOWED_GRADE_KEYS.has(gk)) {
                errors.push({
                  code: "UNKNOWN_OR_FORBIDDEN_KEY",
                  detail: `frames[${idx}].manualGrade.${gk}`,
                });
              }
            }
          }
        }
        if (frame.toneProfile !== undefined) {
          const tp = frame.toneProfile;
          if (!tp || typeof tp !== "object" || Array.isArray(tp)) {
            errors.push({ code: "INVALID_TONE_PROFILE", detail: `frames[${idx}].toneProfile` });
          } else {
            for (const tk of Object.keys(tp)) {
              if (!ALLOWED_TONE_PROFILE_KEYS.has(tk)) {
                errors.push({
                  code: "UNKNOWN_OR_FORBIDDEN_KEY",
                  detail: `frames[${idx}].toneProfile.${tk}`,
                });
              }
            }
            if (!ALLOWED_KEY_MOODS.has(tp.keyMood)) {
              errors.push({ code: "INVALID_TONE_PROFILE", detail: `frames[${idx}].toneProfile.keyMood` });
            }
          }
        }
        if (frame.ambientKeywords !== undefined) {
          if (!Array.isArray(frame.ambientKeywords) || frame.ambientKeywords.length > 4) {
            errors.push({ code: "INVALID_AMBIENT_KEYWORDS", detail: `frames[${idx}].ambientKeywords` });
          } else {
            for (const [kIdx, kw] of frame.ambientKeywords.entries()) {
              if (typeof kw !== "string") {
                errors.push({ code: "INVALID_AMBIENT_KEYWORDS", detail: `frames[${idx}].ambientKeywords[${kIdx}]` });
              } else {
                scanTextForSensitiveContent(kw, `frames[${idx}].ambientKeywords[${kIdx}]`, errors);
              }
            }
          }
        }
        if (typeof frame.localCaption === "string") {
          scanTextForSensitiveContent(frame.localCaption, `frames[${idx}].localCaption`, errors);
        }
      }
    }
  }

  const frames = Array.isArray(payload?.frames) ? payload.frames : [];
  const culledCount = frames.filter((f) => f && f.isCulled === true).length;
  const eligibleCount = frames.length - culledCount;

  if (errors.length === 0) {
    return {
      passed: true,
      code: "PRIVACY_FIREWALL_PASSED",
      title: "零原图隐私防火墙已通过",
      explanation:
        "仅外发不透明 asset:// 句柄与端侧 Vision/CoreImage 语义摘要，0 字节原图、0 精确 GPS、0 原始 OCR。",
      rawImageBytes: 0,
      payloadBytes,
      frameCount: frames.length,
      eligibleCount,
      culledCount,
      details: [],
    };
  }

  const primary = errors[0];
  const meta = ERROR_EXPLANATIONS[primary.code] ?? {
    title: `隐私校验拦截 (${primary.code})`,
    explanation: primary.detail,
  };

  return {
    passed: false,
    code: primary.code,
    title: meta.title,
    explanation: meta.explanation,
    rawImageBytes: 0,
    payloadBytes,
    frameCount: frames.length,
    eligibleCount,
    culledCount,
    details: errors.map((e) => `${e.code}: ${e.detail}`),
  };
}

export function evaluateUpstreamAction(action) {
  const errors = [];
  if (!action || typeof action !== "object" || Array.isArray(action)) {
    errors.push({ code: "INVALID_ACTION_OBJECT", detail: "Action must be a JSON object" });
  } else {
    if ("sendDataModel" in action || "dataModel" in action) {
      errors.push({
        code: "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN",
        detail: "Upstream action must not carry sendDataModel or full dataModel",
      });
    }
    if (typeof action.threadId !== "string" || !action.threadId) {
      errors.push({ code: "MISSING_THREAD_ID", detail: "threadId is required" });
    }
    if (typeof action.surfaceId !== "string" || !action.surfaceId) {
      errors.push({ code: "MISSING_SURFACE_ID", detail: "surfaceId is required" });
    }
    if (!ALLOWED_UPSTREAM_ACTIONS.has(action.actionId)) {
      errors.push({ code: "UNKNOWN_ACTION_ID", detail: String(action.actionId) });
    }
    if (
      action.timestamp !== undefined &&
      (!Number.isInteger(action.timestamp) || action.timestamp < 0)
    ) {
      errors.push({ code: "INVALID_TIMESTAMP_FORMAT", detail: String(action.timestamp) });
    }
  }

  if (errors.length === 0) {
    return {
      passed: true,
      code: "UPSTREAM_ACTION_VALID",
      title: "精简上行动作通过校验",
      explanation: "仅携带离散 actionId 与必要目标参数，未回传全量 dataModel。",
      details: [],
    };
  }

  const primary = errors[0];
  const meta = ERROR_EXPLANATIONS[primary.code] ?? {
    title: `上行动作拦截 (${primary.code})`,
    explanation: primary.detail,
  };
  return {
    passed: false,
    code: primary.code,
    title: meta.title,
    explanation: meta.explanation,
    details: errors.map((e) => `${e.code}: ${e.detail}`),
  };
}

export function summarizeEvent(ev) {
  if (!ev || typeof ev !== "object") {
    return { badge: "UNKNOWN", tone: "danger", summary: "畸形事件对象" };
  }
  switch (ev.type) {
    case "RUN_STARTED":
      return {
        badge: "RUN_STARTED",
        tone: "info",
        summary: `启动 AG-UI 会话 ${ev.runId ?? ""}`.trim(),
      };
    case "RUN_FINISHED":
      return {
        badge: "RUN_FINISHED",
        tone: "success",
        summary: "下行事件流完成（后续调色与撤销全部端侧本地执行）",
      };
    case "RUN_ERROR":
      return {
        badge: "RUN_ERROR",
        tone: "danger",
        summary: ev.message ?? ev.code ?? "运行错误",
      };
    case "TEXT_MESSAGE_START":
      return {
        badge: "TEXT_MESSAGE_START",
        tone: "neutral",
        summary: `策展摘要流开始 (${ev.messageId ?? "msg"})`,
      };
    case "TEXT_MESSAGE_CONTENT": {
      const text = String(ev.delta ?? "");
      return {
        badge: "TEXT_MESSAGE_CONTENT",
        tone: "accent",
        summary: text.slice(0, 44) + (text.length > 44 ? "…" : ""),
      };
    }
    case "TEXT_MESSAGE_END":
      return {
        badge: "TEXT_MESSAGE_END",
        tone: "neutral",
        summary: "策展摘要流结束",
      };
    case "STATE_SNAPSHOT": {
      const lockedCount = Object.keys(ev.snapshot?.lockedAssets ?? {}).length;
      return {
        badge: "STATE_SNAPSHOT",
        tone: "teal",
        summary:
          lockedCount > 0
            ? `同步状态快照 · 已锁定 ${lockedCount} 张保护资产`
            : `同步状态快照 (${ev.snapshot?.narrativeStyle ?? "editorial"})`,
      };
    }
    case "STATE_DELTA": {
      const paths = (ev.delta ?? []).map((d) => `${d.op} ${d.path}`).join(", ");
      return {
        badge: "STATE_DELTA · RFC 6902",
        tone: "teal",
        summary: paths || "状态增量补丁",
      };
    }
    case "CUSTOM": {
      if (ev.name === "foliozero.reasoning.v1") {
        const text = String(ev.value?.delta ?? "策展推理过程");
        return {
          badge: "CUSTOM · reasoning",
          tone: "purple",
          summary: text.slice(0, 46) + (text.length > 46 ? "…" : ""),
        };
      }
      if (ev.name === "foliozero.a2ui.v1") {
        const msg = ev.value ?? {};
        if (msg.createSurface) {
          return {
            badge: "A2UI · createSurface",
            tone: "success",
            summary: `创建画布 "${msg.createSurface.surfaceId}" · root=${msg.createSurface.rootComponentId ?? "MISSING"}`,
          };
        }
        if (msg.updateDataModel) {
          return {
            badge: `A2UI · updateDataModel (${msg.updateDataModel.path})`,
            tone: "teal",
            summary: `写入 ${msg.updateDataModel.path} 到 ${msg.updateDataModel.surfaceId}`,
          };
        }
        if (msg.updateComponents) {
          const names = (msg.updateComponents.components ?? [])
            .map((c) => Object.keys(c.component ?? {})[0])
            .filter(Boolean);
          return {
            badge: "A2UI · updateComponents",
            tone: "accent",
            summary: `增量挂载 ${names.length} 个杂志积木：${names.slice(0, 3).join(", ")}${names.length > 3 ? "…" : ""}`,
          };
        }
        if (msg.deleteSurface) {
          return {
            badge: "A2UI · deleteSurface",
            tone: "warning",
            summary: `销毁画布 ${msg.deleteSurface.surfaceId}`,
          };
        }
      }
      return {
        badge: `CUSTOM · ${ev.name ?? "unknown"}`,
        tone: "warning",
        summary: "未知扩展事件",
      };
    }
    default:
      return {
        badge: String(ev.type),
        tone: "warning",
        summary: "未识别事件类型",
      };
  }
}

function setByJsonPointer(obj, pointer, value) {
  const parts = pointer
    .replace(/^\//, "")
    .split("/")
    .filter(Boolean);
  if (parts.length === 0) return;
  let cur = obj;
  for (let i = 0; i < parts.length - 1; i++) {
    const key = parts[i];
    if (!cur[key] || typeof cur[key] !== "object") cur[key] = {};
    cur = cur[key];
  }
  cur[parts[parts.length - 1]] = structuredClone(value);
}

export function getByJsonPointer(obj, pointer) {
  if (typeof pointer !== "string" || !pointer.startsWith("/")) return undefined;
  const parts = pointer
    .replace(/^\//, "")
    .split("/")
    .filter(Boolean);
  let cur = obj;
  for (const part of parts) {
    if (cur == null || typeof cur !== "object") return undefined;
    cur = cur[part];
  }
  return cur;
}

function applyJsonPatch(target, ops) {
  for (const op of ops) {
    if (!op || typeof op.path !== "string" || !op.path.startsWith("/")) continue;
    if (op.op === "add" || op.op === "replace") {
      setByJsonPointer(target, op.path, op.value);
    } else if (op.op === "remove") {
      const parts = op.path.replace(/^\//, "").split("/").filter(Boolean);
      if (parts.length === 0) continue;
      let cur = target;
      for (let i = 0; i < parts.length - 1; i++) {
        if (!cur || typeof cur !== "object") return;
        cur = cur[parts[i]];
      }
      if (cur && typeof cur === "object") {
        delete cur[parts[parts.length - 1]];
      }
    }
  }
}

function gradesEqual(a, b) {
  if (!a || !b) return false;
  return (
    a.tempDeltaK === b.tempDeltaK &&
    a.contrast === b.contrast &&
    a.fade === b.fade &&
    a.grain === b.grain &&
    (a.exposureEv ?? null) === (b.exposureEv ?? null)
  );
}

function checkSingleEvent(ev, ctx, catalogSpec) {
  const hostChromeSet = ctx.hostChromeSet;
  const catalogComponents = ctx.catalogComponents;

  if (!ev || typeof ev !== "object") {
    return { code: "INVALID_EVENT_OBJECT", detail: "Event is not an object" };
  }
  if (!ALLOWED_AG_UI_TYPES.has(ev.type)) {
    return { code: "UNKNOWN_AG_UI_EVENT", detail: `Unknown AG-UI event: ${ev.type}` };
  }
  if (!Number.isInteger(ev.seq)) {
    return { code: "INVALID_SEQ", detail: `Invalid seq: ${ev.seq}` };
  }
  if (ev.seq > ctx.expectedSeq) {
    return {
      code: "SEQ_GAP_DETECTED",
      detail: `Expected seq=${ctx.expectedSeq}, got seq=${ev.seq} (missing frame ${ctx.expectedSeq})`,
    };
  }
  if (ev.seq < ctx.expectedSeq) {
    return {
      code: "NON_MONOTONIC_SEQ",
      detail: `Expected seq=${ctx.expectedSeq}, got seq=${ev.seq}`,
    };
  }
  ctx.expectedSeq = ev.seq + 1;

  if (ev.timestamp !== undefined && (!Number.isInteger(ev.timestamp) || ev.timestamp < 0)) {
    return {
      code: "INVALID_TIMESTAMP_FORMAT",
      detail: `timestamp must be integer epoch-ms, got ${typeof ev.timestamp}`,
    };
  }

  if ("patches" in ev) {
    return {
      code: "LEGACY_STATE_DELTA_PATCHES_FORBIDDEN",
      detail: "Legacy STATE_DELTA.patches is forbidden; use RFC 6902 delta array",
    };
  }

  if (ev.type === "STATE_DELTA") {
    if (!Array.isArray(ev.delta) || ev.delta.length === 0) {
      return { code: "INVALID_STATE_DELTA_ARRAY", detail: "STATE_DELTA requires non-empty delta" };
    }
    for (const op of ev.delta) {
      if (
        !op ||
        typeof op !== "object" ||
        !ALLOWED_JSON_PATCH_OPS.has(op.op) ||
        typeof op.path !== "string" ||
        !op.path.startsWith("/")
      ) {
        return { code: "INVALID_RFC6902_PATCH_OP", detail: "Malformed JSON Patch op" };
      }
    }
  }

  if (ev.type === "STATE_SNAPSHOT" && ev.snapshot && typeof ev.snapshot === "object") {
    const snap = ev.snapshot;
    const snapSurfaceId = typeof snap.surfaceId === "string" ? snap.surfaceId : "*";
    if (snap.lockedAssets && typeof snap.lockedAssets === "object") {
      for (const [token, info] of Object.entries(snap.lockedAssets)) {
        if (info && typeof info === "object" && info.locked === true) {
          ctx.lockedAssets.set(token, info);
          if (info.role === "cover") {
            ctx.lockedCovers.set(snapSurfaceId, {
              assetToken: token,
              manualGrade: info.manualGrade,
            });
          }
        }
      }
    }
  }

  if (ev.type === "CUSTOM") {
    if (!ALLOWED_CUSTOM_NAMES.has(ev.name)) {
      return { code: "UNKNOWN_CUSTOM_NAMESPACE", detail: `Unknown namespace: ${ev.name}` };
    }

    if (ev.name === "foliozero.a2ui.v1") {
      const msg = ev.value ?? {};
      const keys = Object.keys(msg);
      if (keys.length !== 1) {
        return {
          code: "A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY",
          detail: "A2UI v1.0 envelope must have exactly one top-level command",
        };
      }
      const kind = keys[0];
      if (LEGACY_A2UI_ENVELOPES.has(kind)) {
        return {
          code: "LEGACY_A2UI_ENVELOPE_FORBIDDEN",
          detail: `Legacy A2UI command "${kind}" is forbidden in v1.0`,
        };
      }
      if (!ALLOWED_A2UI_ENVELOPES.has(kind)) {
        return { code: "UNKNOWN_A2UI_ENVELOPE", detail: `Unknown A2UI command "${kind}"` };
      }

      if (kind === "createSurface") {
        const cs = msg.createSurface ?? {};
        if (!cs.surfaceId || typeof cs.surfaceId !== "string") {
          return { code: "MISSING_SURFACE_ID", detail: "createSurface requires surfaceId" };
        }
        if (cs.catalogId !== catalogSpec.catalogId) {
          return {
            code: "CATALOG_ID_MISMATCH",
            detail: `Expected ${catalogSpec.catalogId}, got ${cs.catalogId}`,
          };
        }
        if (cs.sendDataModel === true) {
          return {
            code: "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN",
            detail: "createSurface.sendDataModel=true is forbidden by FolioZero privacy contract",
          };
        }
        if (!cs.rootComponentId || typeof cs.rootComponentId !== "string") {
          return {
            code: "MISSING_ROOT_COMPONENT",
            detail: `createSurface("${cs.surfaceId}") missing required rootComponentId`,
          };
        }
        ctx.createdSurfaces.set(cs.surfaceId, {
          rootComponentId: cs.rootComponentId,
          deleted: false,
        });
      } else if (kind === "updateComponents") {
        const { surfaceId, components } = msg.updateComponents ?? {};
        if (!surfaceId || !Array.isArray(components) || components.length === 0) {
          return { code: "INVALID_UPDATE_COMPONENTS", detail: "updateComponents requires components" };
        }
        const map = ctx.surfaceComponents.get(surfaceId) ?? new Map();
        const lockedCover = ctx.lockedCovers.get(surfaceId) ?? ctx.lockedCovers.get("*");

        for (const node of components) {
          const compNames = Object.keys(node.component ?? {});
          if (compNames.length !== 1) {
            return {
              code: "INVALID_COMPONENT_WRAPPER",
              detail: `Node "${node.id}" wrapper must contain exactly one component`,
            };
          }
          const compName = compNames[0];
          if (hostChromeSet.has(compName)) {
            return {
              code: "HOST_CHROME_FORBIDDEN_IN_CATALOG",
              detail: `Host Chrome "${compName}" is excluded from ${catalogSpec.catalogId} and cannot be emitted by model`,
              offendingComponent: compName,
            };
          }
          const specDef = catalogComponents[compName];
          if (!specDef) {
            return {
              code: "UNKNOWN_A2UI_COMPONENT",
              detail: `Unregistered component "${compName}" rejected by ${catalogSpec.catalogId} whitelist`,
              offendingComponent: compName,
            };
          }
          const props = node.component[compName] ?? {};
          for (const reqProp of specDef.requiredProps ?? []) {
            if (!(reqProp in props)) {
              return {
                code: "MISSING_REQUIRED_PROP",
                detail: `${compName} missing required prop "${reqProp}"`,
                offendingComponent: compName,
              };
            }
          }
          if (typeof props.assetToken === "string" && !ALLOWED_ASSET_TOKEN.test(props.assetToken)) {
            return {
              code: "INVALID_ASSET_TOKEN",
              detail: `Invalid assetToken: ${props.assetToken}`,
              offendingComponent: compName,
            };
          }
          if (compName === "HeroSpread") {
            if (lockedCover) {
              if (props.assetToken !== lockedCover.assetToken || props.locked === false) {
                return {
                  code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
                  detail: `Attempted to overwrite locked cover ${lockedCover.assetToken} with ${props.assetToken}`,
                  offendingComponent: compName,
                };
              }
            } else if (props.locked === true && typeof props.assetToken === "string") {
              ctx.lockedCovers.set(surfaceId, { assetToken: props.assetToken });
            }
          }
          map.set(node.id, { compName, props });
        }
        ctx.surfaceComponents.set(surfaceId, map);
      } else if (kind === "updateDataModel") {
        const { surfaceId, path: ptr, value } = msg.updateDataModel ?? {};
        if (!surfaceId || typeof ptr !== "string" || !ptr.startsWith("/")) {
          return { code: "INVALID_JSON_POINTER", detail: `Invalid JSON Pointer: ${ptr}` };
        }
        if (ptr === "/frames" && Array.isArray(value)) {
          for (const frame of value) {
            if (!ALLOWED_ASSET_TOKEN.test(frame?.assetToken ?? "")) {
              return {
                code: "INVALID_ASSET_TOKEN",
                detail: `Invalid assetToken in /frames: ${frame?.assetToken}`,
              };
            }
            const lockInfo = ctx.lockedAssets.get(frame?.assetToken);
            if (lockInfo) {
              if (frame.locked === false) {
                return {
                  code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
                  detail: `Locked frame ${frame.assetToken} cannot be unlocked by model`,
                };
              }
              if (lockInfo.manualGrade && !gradesEqual(lockInfo.manualGrade, frame.manualGrade)) {
                return {
                  code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
                  detail: `Locked manualGrade for ${frame.assetToken} cannot be overwritten`,
                };
              }
            }
          }
        }
        if (ptr === "/layoutMeta" && value && typeof value === "object") {
          const lockedCover = ctx.lockedCovers.get(surfaceId) ?? ctx.lockedCovers.get("*");
          if (lockedCover) {
            if (value.preservedCoverToken && value.preservedCoverToken !== lockedCover.assetToken) {
              return {
                code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
                detail: `preservedCoverToken mismatch for ${lockedCover.assetToken}`,
              };
            }
            if (
              lockedCover.manualGrade &&
              value.preservedManualGrade &&
              !gradesEqual(lockedCover.manualGrade, value.preservedManualGrade)
            ) {
              return {
                code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
                detail: `preservedManualGrade mismatch for ${lockedCover.assetToken}`,
              };
            }
          }
        }
      } else if (kind === "deleteSurface") {
        const { surfaceId } = msg.deleteSurface ?? {};
        if (!surfaceId) {
          return { code: "MISSING_SURFACE_ID", detail: "deleteSurface requires surfaceId" };
        }
        if (ctx.createdSurfaces.has(surfaceId)) {
          ctx.createdSurfaces.get(surfaceId).deleted = true;
        }
      }
    }
  }

  return null;
}

/**
 * Replays an AG-UI 1.0 + A2UI v1.0 event stream up to targetFrameIndex.
 * Optionally accepts baseState (e.g., for Patch-in-Place relayout over an existing surface).
 */
export function replaySessionToFrame(events, targetFrameIndex, catalogSpec, baseState = null) {
  const hostChromeSet = new Set(
    (catalogSpec.hostChromeExcludedFromCatalog ?? []).map((x) => x.name),
  );
  const catalogComponents = { ...(catalogSpec.editorialComponents ?? {}) };

  const clampedTarget =
    events.length === 0 ? -1 : Math.max(-1, Math.min(targetFrameIndex, events.length - 1));

  const state = {
    frameIndex: clampedTarget,
    totalFrames: events.length,
    status: clampedTarget < 0 ? (baseState ? "ready" : "idle") : "streaming",
    threadId: baseState?.threadId ?? null,
    runId: null,
    reasoningSteps: [],
    assistantText: "",
    surfaceId: baseState?.surfaceId ?? null,
    rootId: baseState?.rootId ?? null,
    catalogId: baseState?.catalogId ?? catalogSpec.catalogId,
    surfaceTheme: baseState?.surfaceTheme ?? "editorial_classic",
    surfaceTitle: baseState?.surfaceTitle ?? "",
    surfaceReady: Boolean(baseState?.surfaceReady),
    appState: baseState?.appState ? structuredClone(baseState.appState) : {},
    lockedAssets: baseState?.lockedAssets ? structuredClone(baseState.lockedAssets) : {},
    components: baseState?.components ? structuredClone(baseState.components) : {},
    dataModel: baseState?.dataModel ? structuredClone(baseState.dataModel) : {},
    violations: [],
    frameSummaries: events.map((ev, idx) => ({
      index: idx,
      seq: ev.seq,
      type: ev.type,
      timestamp: ev.timestamp,
      ...summarizeEvent(ev),
      violation: null,
    })),
  };

  // Pre-annotate violations across all frames so timeline badges highlight offending frames up front
  const scanCtx = {
    expectedSeq: 1,
    hostChromeSet,
    catalogComponents,
    createdSurfaces: new Map(),
    surfaceComponents: new Map(),
    lockedCovers: new Map(),
    lockedAssets: new Map(),
  };

  if (baseState?.surfaceId && baseState?.rootId) {
    scanCtx.createdSurfaces.set(baseState.surfaceId, {
      rootComponentId: baseState.rootId,
      deleted: false,
    });
    const map = new Map();
    for (const [id, entry] of Object.entries(baseState.components ?? {})) {
      map.set(id, { compName: entry.compName, props: entry.props });
    }
    scanCtx.surfaceComponents.set(baseState.surfaceId, map);
  }

  for (let i = 0; i < events.length; i++) {
    const ev = events[i];
    const err = checkSingleEvent(ev, scanCtx, catalogSpec);
    if (err) {
      const meta = ERROR_EXPLANATIONS[err.code] ?? {
        title: err.code,
        explanation: err.detail,
      };
      state.frameSummaries[i].violation = {
        frameIndex: i,
        seq: ev.seq,
        ...err,
        title: meta.title,
        explanation: meta.explanation,
      };
    }
  }

  // Execute replay up to clampedTarget
  const runCtx = {
    expectedSeq: 1,
    hostChromeSet,
    catalogComponents,
    createdSurfaces: new Map(),
    surfaceComponents: new Map(),
    lockedCovers: new Map(),
    lockedAssets: new Map(),
  };

  if (baseState?.surfaceId && baseState?.rootId) {
    runCtx.createdSurfaces.set(baseState.surfaceId, {
      rootComponentId: baseState.rootId,
      deleted: false,
    });
    const map = new Map();
    for (const [id, entry] of Object.entries(baseState.components ?? {})) {
      map.set(id, { compName: entry.compName, props: entry.props });
    }
    runCtx.surfaceComponents.set(baseState.surfaceId, map);
  }

  const pushViolation = (idx, ev, err) => {
    const meta = ERROR_EXPLANATIONS[err.code] ?? {
      title: `协议安全门禁拦截 (${err.code})`,
      explanation: err.detail,
    };
    const v = {
      frameIndex: idx,
      seq: ev.seq,
      code: err.code,
      title: meta.title,
      explanation: meta.explanation,
      detail: err.detail,
      offendingComponent: err.offendingComponent ?? null,
      rawEvent: ev,
    };
    state.violations.push(v);
    if (state.frameSummaries[idx] && !state.frameSummaries[idx].violation) {
      state.frameSummaries[idx].violation = v;
    }
    state.status = "blocked";
    state.surfaceReady = false;
  };

  for (let i = 0; i <= clampedTarget; i++) {
    const ev = events[i];
    if (ev.threadId) state.threadId = ev.threadId;
    if (ev.runId) state.runId = ev.runId;

    const err = checkSingleEvent(ev, runCtx, catalogSpec);
    if (err) {
      pushViolation(i, ev, err);
      break;
    }

    if (ev.type === "TEXT_MESSAGE_CONTENT" && typeof ev.delta === "string") {
      state.assistantText += ev.delta;
    } else if (ev.type === "STATE_SNAPSHOT" && ev.snapshot && typeof ev.snapshot === "object") {
      state.appState = structuredClone(ev.snapshot);
      if (ev.snapshot.lockedAssets && typeof ev.snapshot.lockedAssets === "object") {
        state.lockedAssets = structuredClone(ev.snapshot.lockedAssets);
      }
      if (ev.snapshot.narrativeStyle) {
        state.surfaceTheme = ev.snapshot.narrativeStyle;
      }
    } else if (ev.type === "STATE_DELTA" && Array.isArray(ev.delta)) {
      applyJsonPatch(state.appState, ev.delta);
      if (state.appState.narrativeStyle) {
        state.surfaceTheme = state.appState.narrativeStyle;
      }
    } else if (ev.type === "RUN_ERROR") {
      pushViolation(i, ev, {
        code: ev.code ?? "RUN_ERROR",
        detail: ev.message ?? "Server returned RUN_ERROR",
      });
      break;
    } else if (ev.type === "CUSTOM") {
      if (ev.name === "foliozero.reasoning.v1") {
        if (typeof ev.value?.delta === "string") {
          state.reasoningSteps.push(ev.value.delta);
        }
      } else if (ev.name === "foliozero.a2ui.v1") {
        const msg = ev.value ?? {};
        if (msg.createSurface) {
          const cs = msg.createSurface;
          state.surfaceId = cs.surfaceId;
          state.catalogId = cs.catalogId;
          state.rootId = cs.rootComponentId;
          if (cs.theme) state.surfaceTheme = cs.theme;
          if (cs.title) state.surfaceTitle = cs.title;
        } else if (msg.updateDataModel) {
          const { surfaceId, path: ptr, op = "replace", value } = msg.updateDataModel;
          state.surfaceId = surfaceId;
          if (op === "remove") {
            applyJsonPatch(state.dataModel, [{ op: "remove", path: ptr }]);
          } else {
            setByJsonPointer(state.dataModel, ptr, value);
          }
        } else if (msg.updateComponents) {
          const { surfaceId, components = [] } = msg.updateComponents;
          state.surfaceId = surfaceId;
          for (const node of components) {
            const compName = Object.keys(node.component)[0];
            const props = structuredClone(node.component[compName] ?? {});
            state.components[node.id] = {
              id: node.id,
              compName,
              props,
              layer: "editorial",
            };
          }
          if (state.rootId && state.components[state.rootId]) {
            state.surfaceReady = true;
            if (state.status !== "blocked") state.status = "ready";
          }
        } else if (msg.deleteSurface) {
          state.components = {};
          state.rootId = null;
          state.surfaceReady = false;
        }
      }
    } else if (ev.type === "RUN_FINISHED") {
      // Final structural check when stream finishes: root must exist and no dangling children
      if (state.surfaceId && state.rootId) {
        if (!state.components[state.rootId]) {
          pushViolation(i, ev, {
            code: "MISSING_ROOT_COMPONENT",
            detail: `Surface "${state.surfaceId}" rootComponentId="${state.rootId}" was never mounted`,
          });
          break;
        }
        let dangling = null;
        for (const entry of Object.values(state.components)) {
          if (Array.isArray(entry.props?.children)) {
            for (const cid of entry.props.children) {
              if (!state.components[cid]) {
                dangling = `${entry.compName}("${entry.id}") -> missing child "${cid}"`;
                break;
              }
            }
          }
          if (dangling) break;
        }
        if (dangling) {
          pushViolation(i, ev, { code: "DANGLING_CHILD_REF", detail: dangling });
          break;
        }
      }
      if (state.status !== "blocked") {
        state.status = "finished";
      }
    }
  }

  return state;
}
