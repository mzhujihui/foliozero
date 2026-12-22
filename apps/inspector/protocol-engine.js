/**
 * RollMorph Client-Side AG-UI / A2UI 1.0 Protocol Replay & Security Guard Engine
 * Pure ES Module with zero external dependencies — shared by browser UI and Node tests.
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
  "rollmorph.a2ui.v1",
  "rollmorph.reasoning.v1",
]);

const ALLOWED_ASSET_TOKEN = /^asset:\/\/[a-z0-9_-]+\/[a-z0-9_-]+$/;
const FORBIDDEN_VALUE_PATTERNS = [/data:image\//i, /;base64,/i, /^\/9j\//, /^iVBORw0KGgo/];
const ALLOWED_PAYLOAD_KEYS = new Set([
  "batchId",
  "modeHint",
  "userConfirmedRedaction",
  "userGoal",
  "items",
]);
const ALLOWED_ITEM_KEYS = new Set(["assetToken", "label", "attributes", "riskNotes"]);

const ERROR_EXPLANATIONS = {
  HOST_CHROME_FORBIDDEN_IN_CATALOG: {
    title: "已拦截宿主外壳越权伪造",
    explanation:
      "安全红线：模型企图直接生成由 App 宿主写死控制的危险操作或安全外壳组件，A2UI 1.0 渲染器拒绝挂载并强制降级至 FallbackErrorCard。",
  },
  UNKNOWN_A2UI_COMPONENT: {
    title: "已拦截未注册 A2UI 组件",
    explanation:
      "组件白名单门禁检测到未在 rollmorph.catalog.v1 注册的组件（如任意 HTML / WebView），为防止脚本注入与未知渲染崩溃已当场阻断。",
  },
  NON_MONOTONIC_SEQ: {
    title: "已拦截非单调事件序列号",
    explanation:
      "AG-UI 事件流 seq 未严格递增，存在重复回放或乱序包风险，渲染状态机已中止挂载并保护当前本地数据。",
  },
  MISSING_ROOT_COMPONENT: {
    title: "已拦截缺失根节点的畸形 Surface",
    explanation:
      "beginRendering 指向的 root 组件在扁平组件表中不存在，无法安全构建 UI 树，已触发确定性兜底错误卡。",
  },
  DANGLING_CHILD_REF: {
    title: "已拦截悬空子节点引用",
    explanation: "容器组件引用了未注册的子节点 ID，已触发 FallbackErrorCard 防止白屏。",
  },
  MISSING_REQUIRED_PROP: {
    title: "已拦截残缺必需属性",
    explanation: "组件缺少 Catalog 契约声明的必填字段，拒绝渲染半残组件。",
  },
  CATALOG_ID_MISMATCH: {
    title: "Catalog 版本不匹配",
    explanation: "收到的 catalogId 与客户端支持的 rollmorph.catalog.v1 不一致。",
  },
  FORBIDDEN_IMAGE_OR_RAW_CONTENT: {
    title: "已拦截原图 / Base64 数据偷渡",
    explanation: "零原图协议防火墙检测到 data:image 或 base64 编码二进制片段，已阻止外发。",
  },
  UNKNOWN_OR_FORBIDDEN_KEY: {
    title: "已拦截未白名单字段（疑似原始 OCR 文本）",
    explanation: "外发载荷包含未在 PrivacyPayload Schema 中允许的字段，防止未脱敏隐私文本泄露。",
  },
  INVALID_ASSET_TOKEN: {
    title: "已拦截非不透明图片路径",
    explanation: "assetToken 必须为 asset://<batch>/<item>，严禁上传本地文件路径或系统相册标识。",
  },
  REDACTION_NOT_CONFIRMED: {
    title: "已拦截未确认脱敏的请求",
    explanation: "userConfirmedRedaction 不为 true，必须在端侧隐私 X 光滑块经用户手动确认后才能外发。",
  },
};

export function utf8ByteLength(str) {
  return new TextEncoder().encode(str).length;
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
      itemCount: 0,
      details: ["Unable to serialize payload"],
    };
  }

  const payloadBytes = utf8ByteLength(serialized);
  const errors = [];

  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    errors.push({ code: "INVALID_PAYLOAD_OBJECT", detail: "Payload must be a JSON object" });
  } else {
    for (const re of FORBIDDEN_VALUE_PATTERNS) {
      if (re.test(serialized)) {
        errors.push({
          code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT",
          detail: "Detected forbidden image/base64 binary signature",
        });
        break;
      }
    }

    for (const key of Object.keys(payload)) {
      if (!ALLOWED_PAYLOAD_KEYS.has(key)) {
        errors.push({ code: "UNKNOWN_OR_FORBIDDEN_KEY", detail: `root.${key}` });
      }
    }

    if (payload.userConfirmedRedaction !== true) {
      errors.push({
        code: "REDACTION_NOT_CONFIRMED",
        detail: "userConfirmedRedaction must be true",
      });
    }

    if (!Array.isArray(payload.items) || payload.items.length < 2 || payload.items.length > 40) {
      errors.push({
        code: "INVALID_ITEMS_COUNT",
        detail: "items must contain between 2 and 40 entries",
      });
    } else {
      for (const [idx, item] of payload.items.entries()) {
        if (!item || typeof item !== "object") {
          errors.push({ code: "INVALID_ITEM", detail: `items[${idx}] must be an object` });
          continue;
        }
        for (const k of Object.keys(item)) {
          if (!ALLOWED_ITEM_KEYS.has(k)) {
            errors.push({ code: "UNKNOWN_OR_FORBIDDEN_KEY", detail: `items[${idx}].${k}` });
          }
        }
        if (typeof item.assetToken !== "string" || !ALLOWED_ASSET_TOKEN.test(item.assetToken)) {
          errors.push({
            code: "INVALID_ASSET_TOKEN",
            detail: `items[${idx}].assetToken=${String(item.assetToken)}`,
          });
        }
      }
    }
  }

  if (errors.length === 0) {
    return {
      passed: true,
      code: "PRIVACY_FIREWALL_PASSED",
      title: "零原图隐私防火墙已通过",
      explanation: "仅包含不透明 asset:// Token 与用户确认的结构化指标，原图 0 字节外发。",
      rawImageBytes: 0,
      payloadBytes,
      itemCount: payload.items.length,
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
    itemCount: Array.isArray(payload?.items) ? payload.items.length : 0,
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
        summary: `启动会话 ${ev.runId ?? ""}`.trim(),
      };
    case "RUN_FINISHED":
      return {
        badge: "RUN_FINISHED",
        tone: "success",
        summary: "下行事件流完成（后续滑块重排全端侧本地执行）",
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
        summary: `助手消息开始 (${ev.messageId ?? "msg"})`,
      };
    case "TEXT_MESSAGE_CONTENT":
      return {
        badge: "TEXT_MESSAGE_CONTENT",
        tone: "accent",
        summary: String(ev.delta ?? "").slice(0, 44) + (String(ev.delta ?? "").length > 44 ? "…" : ""),
      };
    case "TEXT_MESSAGE_END":
      return {
        badge: "TEXT_MESSAGE_END",
        tone: "neutral",
        summary: "助手结论输出完毕",
      };
    case "CUSTOM": {
      if (ev.name === "rollmorph.reasoning.v1") {
        return {
          badge: "CUSTOM · reasoning",
          tone: "purple",
          summary: String(ev.value?.delta ?? "端侧脱敏推理摘要").slice(0, 44),
        };
      }
      if (ev.name === "rollmorph.a2ui.v1") {
        const msg = ev.value ?? {};
        if (msg.dataModelUpdate) {
          return {
            badge: `A2UI · dataModel (${msg.dataModelUpdate.path})`,
            tone: "teal",
            summary: `写入 ${msg.dataModelUpdate.path} 到 ${msg.dataModelUpdate.surfaceId}`,
          };
        }
        if (msg.surfaceUpdate) {
          const names = (msg.surfaceUpdate.components ?? [])
            .map((c) => Object.keys(c.component ?? {})[0])
            .filter(Boolean);
          return {
            badge: "A2UI · surfaceUpdate",
            tone: "accent",
            summary: `挂载 ${names.length} 个节点：${names.slice(0, 4).join(", ")}${names.length > 4 ? "…" : ""}`,
          };
        }
        if (msg.beginRendering) {
          return {
            badge: "A2UI · beginRendering",
            tone: "success",
            summary: `挂载根节点 "${msg.beginRendering.root}" (${msg.beginRendering.catalogId})`,
          };
        }
        if (msg.deleteSurface) {
          return {
            badge: "A2UI · deleteSurface",
            tone: "warning",
            summary: `销毁 Surface ${msg.deleteSurface.surfaceId}`,
          };
        }
      }
      return {
        badge: `CUSTOM · ${ev.name ?? "unknown"}`,
        tone: "warning",
        summary: "扩展事件",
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

export function replaySessionToFrame(events, targetFrameIndex, catalogSpec) {
  const hostChromeSet = new Set(
    (catalogSpec.hostChromeExcludedFromCatalog ?? []).map((x) => x.name),
  );
  const primitives = catalogSpec.primitives ?? {};
  const domainComponents = catalogSpec.domainComponents ?? {};
  const catalogComponents = { ...primitives, ...domainComponents };

  const clampedTarget =
    events.length === 0 ? -1 : Math.max(-1, Math.min(targetFrameIndex, events.length - 1));

  const state = {
    frameIndex: clampedTarget,
    totalFrames: events.length,
    status: clampedTarget < 0 ? "idle" : "streaming",
    threadId: null,
    runId: null,
    reasoningSteps: [],
    assistantText: "",
    surfaceId: null,
    rootId: null,
    catalogId: null,
    beginRendered: false,
    components: {},
    dataModel: {},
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

  let prevSeq = 0;

  const pushViolation = (idx, ev, code, detail, offendingComponent = null) => {
    const meta = ERROR_EXPLANATIONS[code] ?? {
      title: `协议安全门禁拦截 (${code})`,
      explanation: detail,
    };
    const v = {
      frameIndex: idx,
      seq: ev.seq,
      code,
      title: meta.title,
      explanation: meta.explanation,
      detail,
      offendingComponent,
      rawEvent: ev,
    };
    state.violations.push(v);
    if (state.frameSummaries[idx] && !state.frameSummaries[idx].violation) {
      state.frameSummaries[idx].violation = v;
    }
    state.status = "blocked";
  };

  // Pre-annotate violations across all frames so timeline badges show red markers up front,
  // while state mutation only executes up to clampedTarget.
  let scanPrevSeq = 0;
  const scanSurfaces = new Map();
  for (let i = 0; i < events.length; i++) {
    const ev = events[i];
    let frameErr = null;
    if (!ALLOWED_AG_UI_TYPES.has(ev.type)) {
      frameErr = { code: "UNKNOWN_AG_UI_EVENT", detail: `Unknown event type: ${ev.type}` };
    } else if (!Number.isInteger(ev.seq) || ev.seq <= scanPrevSeq) {
      frameErr = { code: "NON_MONOTONIC_SEQ", detail: `seq=${ev.seq} <= prevSeq=${scanPrevSeq}` };
    }
    scanPrevSeq = ev.seq;

    if (!frameErr && ev.type === "CUSTOM" && ev.name === "rollmorph.a2ui.v1") {
      const msg = ev.value ?? {};
      if (msg.surfaceUpdate) {
        const { surfaceId, components = [] } = msg.surfaceUpdate;
        const map = scanSurfaces.get(surfaceId) ?? new Map();
        for (const node of components) {
          const compName = Object.keys(node.component ?? {})[0];
          if (!compName) {
            frameErr = { code: "INVALID_COMPONENT_WRAPPER", detail: `Node ${node.id}` };
            break;
          }
          if (hostChromeSet.has(compName)) {
            frameErr = {
              code: "HOST_CHROME_FORBIDDEN_IN_CATALOG",
              detail: `Host Chrome "${compName}" is forbidden in model A2UI payloads`,
              offendingComponent: compName,
            };
            break;
          }
          const specDef = catalogComponents[compName];
          if (!specDef) {
            frameErr = {
              code: "UNKNOWN_A2UI_COMPONENT",
              detail: `Unregistered component "${compName}" rejected by catalog whitelist`,
              offendingComponent: compName,
            };
            break;
          }
          const props = node.component[compName] ?? {};
          for (const reqProp of specDef.requiredProps ?? []) {
            if (!(reqProp in props)) {
              frameErr = {
                code: "MISSING_REQUIRED_PROP",
                detail: `${compName} missing required prop "${reqProp}"`,
                offendingComponent: compName,
              };
              break;
            }
          }
          if (frameErr) break;
          map.set(node.id, { compName, props });
        }
        scanSurfaces.set(surfaceId, map);
      } else if (msg.beginRendering) {
        const { surfaceId, root, catalogId } = msg.beginRendering;
        const map = scanSurfaces.get(surfaceId);
        if (catalogId !== catalogSpec.catalogId) {
          frameErr = { code: "CATALOG_ID_MISMATCH", detail: `Unexpected catalogId=${catalogId}` };
        } else if (!map || !map.has(root)) {
          frameErr = {
            code: "MISSING_ROOT_COMPONENT",
            detail: `Surface "${surfaceId}" has no component with id="${root}"`,
          };
        } else {
          for (const [id, entry] of map.entries()) {
            if (entry.compName === "Stack") {
              for (const cid of entry.props.children ?? []) {
                if (!map.has(cid)) {
                  frameErr = {
                    code: "DANGLING_CHILD_REF",
                    detail: `Stack "${id}" references missing child "${cid}"`,
                  };
                  break;
                }
              }
            }
            if (frameErr) break;
          }
        }
      }
    }

    if (frameErr) {
      const meta = ERROR_EXPLANATIONS[frameErr.code] ?? {
        title: frameErr.code,
        explanation: frameErr.detail,
      };
      state.frameSummaries[i].violation = {
        frameIndex: i,
        seq: ev.seq,
        ...frameErr,
        title: meta.title,
        explanation: meta.explanation,
      };
    }
  }

  for (let i = 0; i <= clampedTarget; i++) {
    const ev = events[i];
    if (ev.threadId) state.threadId = ev.threadId;
    if (ev.runId) state.runId = ev.runId;

    if (!ALLOWED_AG_UI_TYPES.has(ev.type)) {
      pushViolation(i, ev, "UNKNOWN_AG_UI_EVENT", `Unknown AG-UI event: ${ev.type}`);
      break;
    }
    if (!Number.isInteger(ev.seq) || ev.seq <= prevSeq) {
      pushViolation(i, ev, "NON_MONOTONIC_SEQ", `seq=${ev.seq} <= prevSeq=${prevSeq}`);
      break;
    }
    prevSeq = ev.seq;

    if (ev.type === "TEXT_MESSAGE_CONTENT" && typeof ev.delta === "string") {
      state.assistantText += ev.delta;
    } else if (ev.type === "RUN_FINISHED") {
      if (state.status !== "blocked") state.status = "finished";
    } else if (ev.type === "RUN_ERROR") {
      pushViolation(i, ev, ev.code ?? "RUN_ERROR", ev.message ?? "Server returned RUN_ERROR");
      break;
    } else if (ev.type === "CUSTOM") {
      if (!ALLOWED_CUSTOM_NAMES.has(ev.name)) {
        pushViolation(i, ev, "UNKNOWN_CUSTOM_NAMESPACE", `Unknown namespace: ${ev.name}`);
        break;
      }
      if (ev.name === "rollmorph.reasoning.v1") {
        if (typeof ev.value?.delta === "string") {
          state.reasoningSteps.push(ev.value.delta);
        }
      } else if (ev.name === "rollmorph.a2ui.v1") {
        const msg = ev.value ?? {};
        const keys = Object.keys(msg);
        if (keys.length !== 1) {
          pushViolation(i, ev, "A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY", "A2UI message must have single key");
          break;
        }
        if (msg.dataModelUpdate) {
          const { surfaceId, path: ptr, value } = msg.dataModelUpdate;
          state.surfaceId = surfaceId;
          if (typeof ptr !== "string" || !ptr.startsWith("/")) {
            pushViolation(i, ev, "INVALID_JSON_POINTER", `Invalid JSON pointer: ${ptr}`);
            break;
          }
          if (ptr === "/items" && Array.isArray(value)) {
            const bad = value.find((it) => !ALLOWED_ASSET_TOKEN.test(it?.assetToken ?? ""));
            if (bad) {
              pushViolation(i, ev, "INVALID_ASSET_TOKEN", `Invalid assetToken: ${bad.assetToken}`);
              break;
            }
          }
          setByJsonPointer(state.dataModel, ptr, value);
        } else if (msg.surfaceUpdate) {
          const { surfaceId, components = [] } = msg.surfaceUpdate;
          state.surfaceId = surfaceId;
          let failed = false;
          for (const node of components) {
            const compNames = Object.keys(node.component ?? {});
            if (compNames.length !== 1) {
              pushViolation(i, ev, "INVALID_COMPONENT_WRAPPER", `Node "${node.id}" wrapper invalid`);
              failed = true;
              break;
            }
            const compName = compNames[0];
            if (hostChromeSet.has(compName)) {
              pushViolation(
                i,
                ev,
                "HOST_CHROME_FORBIDDEN_IN_CATALOG",
                `Component "${compName}" belongs to Host Chrome and cannot be emitted by model`,
                compName,
              );
              failed = true;
              break;
            }
            const specDef = catalogComponents[compName];
            if (!specDef) {
              pushViolation(
                i,
                ev,
                "UNKNOWN_A2UI_COMPONENT",
                `Component "${compName}" is not in ${catalogSpec.catalogId}`,
                compName,
              );
              failed = true;
              break;
            }
            const props = node.component[compName] ?? {};
            for (const reqProp of specDef.requiredProps ?? []) {
              if (!(reqProp in props)) {
                pushViolation(
                  i,
                  ev,
                  "MISSING_REQUIRED_PROP",
                  `${compName} missing required property "${reqProp}"`,
                  compName,
                );
                failed = true;
                break;
              }
            }
            if (failed) break;
            state.components[node.id] = {
              id: node.id,
              compName,
              props,
              layer: Object.prototype.hasOwnProperty.call(primitives, compName)
                ? "primitive"
                : "domain",
            };
          }
          if (failed) break;
        } else if (msg.beginRendering) {
          const { surfaceId, root, catalogId } = msg.beginRendering;
          state.surfaceId = surfaceId;
          state.catalogId = catalogId;
          if (catalogId !== catalogSpec.catalogId) {
            pushViolation(i, ev, "CATALOG_ID_MISMATCH", `Expected ${catalogSpec.catalogId}, got ${catalogId}`);
            break;
          }
          if (!state.components[root]) {
            pushViolation(
              i,
              ev,
              "MISSING_ROOT_COMPONENT",
              `beginRendering requested root="${root}", which is absent from surface "${surfaceId}"`,
            );
            break;
          }
          let dangling = null;
          for (const entry of Object.values(state.components)) {
            if (entry.compName === "Stack") {
              for (const cid of entry.props.children ?? []) {
                if (!state.components[cid]) {
                  dangling = `Stack "${entry.id}" -> missing child "${cid}"`;
                  break;
                }
              }
            }
            if (dangling) break;
          }
          if (dangling) {
            pushViolation(i, ev, "DANGLING_CHILD_REF", dangling);
            break;
          }
          state.rootId = root;
          state.beginRendered = true;
          if (state.status !== "blocked") state.status = "ready";
        } else if (msg.deleteSurface) {
          state.components = {};
          state.rootId = null;
          state.beginRendered = false;
        }
      }
    }
  }

  return state;
}
