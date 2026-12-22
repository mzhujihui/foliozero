#!/usr/bin/env node
/**
 * FolioZero Zero-Dependency Spec, Privacy Firewall, Patch-in-Place & Cross-Platform Registry Gate
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { computeGroupGradePlan } from "./grading-engine.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "../..");

function readJson(relPath) {
  const full = path.join(ROOT, relPath);
  if (!fs.existsSync(full)) {
    throw new Error(`MISSING_REQUIRED_FILE: ${relPath}`);
  }
  return JSON.parse(fs.readFileSync(full, "utf8"));
}

const agUiSchema = readJson("spec/ag-ui-events.schema.json");
const a2uiCatalog = readJson("spec/a2ui-catalog.v1.json");
const privacySchema = readJson("spec/privacy-payload.schema.json");
const gradingSchema = readJson("spec/grading-math.schema.json");

const ALLOWED_AG_UI_TYPES = new Set(agUiSchema.properties.type.enum);
const ALLOWED_CUSTOM_NAMES = new Set(agUiSchema.properties.name.enum);
const ALLOWED_A2UI_ENVELOPES = new Set(a2uiCatalog.envelopeMessages);
const LEGACY_A2UI_ENVELOPES = new Set(["beginRendering", "surfaceUpdate", "dataModelUpdate"]);
const ALLOWED_JSON_PATCH_OPS = new Set(["add", "replace", "remove", "move", "copy", "test"]);
const HOST_CHROME_SET = new Set(a2uiCatalog.hostChromeExcludedFromCatalog.map((x) => x.name));
const CATALOG_COMPONENTS = { ...a2uiCatalog.editorialComponents };

const ALLOWED_ASSET_TOKEN = /^asset:\/\/[a-z0-9_-]+\/[a-z0-9_-]+$/;
const HEX_COLOR_RE = /^#[0-9A-Fa-f]{6}$/;
const ALLOWED_ORIENTATIONS = new Set(["portrait", "landscape", "square"]);
const ALLOWED_SCENE_CATEGORIES = new Set(["daylight", "golden_hour", "night_scene", "indoor", "portrait"]);
const ALLOWED_TONE_KEY_MOODS = new Set(["high_key", "balanced", "low_key", "high_contrast"]);
const ALLOWED_NARRATIVE_STYLES = new Set([
  "editorial_classic",
  "minimal_whitespace",
  "cinematic_contact",
  "architectural_zine",
]);

const FORBIDDEN_BINARY_PATTERNS = [
  /data:image\//i,
  /;base64,/i,
  /^\/9j\//,
  /^iVBORw0KGgo/,
  /^[A-Za-z0-9+/]{32,}={0,2}$/,
];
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
const FORBIDDEN_IMAGE_KEYS = new Set(["rawImage", "imageBytes", "imageBase64", "base64", "pixelBuffer"]);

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
]);
const ALLOWED_SALIENCY_KEYS = new Set(["x", "y", "width", "height"]);
const ALLOWED_GRADE_KEYS = new Set(["tempDeltaK", "contrast", "fade", "grain", "exposureEv"]);
const ALLOWED_TONE_PROFILE_KEYS = new Set(["highlightRatio", "midtoneRatio", "shadowRatio", "keyMood"]);

function scanTextForSensitiveContent(text, fieldLabel, errors) {
  for (const re of FORBIDDEN_BINARY_PATTERNS) {
    if (re.test(text)) {
      errors.push("FORBIDDEN_IMAGE_OR_RAW_CONTENT");
      return;
    }
  }
  for (const re of FORBIDDEN_GPS_TEXT_PATTERNS) {
    if (re.test(text)) {
      errors.push(`FORBIDDEN_GPS_COORDINATES:${fieldLabel}`);
      return;
    }
  }
  for (const re of FORBIDDEN_PII_TEXT_PATTERNS) {
    if (re.test(text)) {
      errors.push(`FORBIDDEN_PII_OR_RAW_OCR:${fieldLabel}`);
      return;
    }
  }
}

function scanForbiddenRecursive(value, errors) {
  if (typeof value === "string") {
    for (const re of FORBIDDEN_BINARY_PATTERNS) {
      if (re.test(value)) {
        errors.push("FORBIDDEN_IMAGE_OR_RAW_CONTENT");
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
      errors.push(`FORBIDDEN_IMAGE_OR_RAW_CONTENT:${key}`);
    } else if (FORBIDDEN_GPS_KEYS.has(key)) {
      errors.push(`FORBIDDEN_GPS_COORDINATES:${key}`);
    } else if (FORBIDDEN_PII_KEYS.has(key)) {
      errors.push(`FORBIDDEN_PII_OR_RAW_OCR:${key}`);
    }
    scanForbiddenRecursive(val, errors);
  }
}

export function validatePrivacyPayload(payload) {
  const errors = [];
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return ["INVALID_PAYLOAD_OBJECT"];
  }

  scanForbiddenRecursive(payload, errors);

  for (const key of Object.keys(payload)) {
    if (!ALLOWED_PAYLOAD_KEYS.has(key)) {
      errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:${key}`);
    }
  }

  if (typeof payload.tripId !== "string" || !/^[a-z0-9_-]{3,40}$/.test(payload.tripId)) {
    errors.push(`INVALID_TRIP_ID:${payload.tripId}`);
  }

  if (payload.userConfirmedAudit !== true) {
    errors.push("AUDIT_NOT_CONFIRMED");
  }

  if (payload.narrativeStyle !== undefined && !ALLOWED_NARRATIVE_STYLES.has(payload.narrativeStyle)) {
    errors.push(`INVALID_NARRATIVE_STYLE:${payload.narrativeStyle}`);
  }

  if (payload.narrativeAnchor !== undefined) {
    if (typeof payload.narrativeAnchor !== "string") {
      errors.push("INVALID_NARRATIVE_ANCHOR");
    } else {
      scanTextForSensitiveContent(payload.narrativeAnchor, "narrativeAnchor", errors);
      if (payload.narrativeAnchor.trim().length === 0 || payload.narrativeAnchor.length > 64) {
        errors.push("INVALID_NARRATIVE_ANCHOR");
      }
    }
  }

  if (!Array.isArray(payload.frames) || payload.frames.length < 1 || payload.frames.length > 60) {
    errors.push("INVALID_FRAMES_COUNT");
    return Array.from(new Set(errors));
  }

  for (const frame of payload.frames) {
    if (!frame || typeof frame !== "object" || Array.isArray(frame)) {
      errors.push("INVALID_FRAME_OBJECT");
      continue;
    }
    for (const key of Object.keys(frame)) {
      if (!ALLOWED_FRAME_KEYS.has(key)) {
        errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:${key}`);
      }
    }
    if (typeof frame.assetToken !== "string" || !ALLOWED_ASSET_TOKEN.test(frame.assetToken)) {
      errors.push(`INVALID_ASSET_TOKEN:${frame.assetToken}`);
    }
    if (typeof frame.aspectRatio !== "number" || !Number.isFinite(frame.aspectRatio) || frame.aspectRatio <= 0 || frame.aspectRatio > 10) {
      errors.push(`INVALID_ASPECT_RATIO:${frame.aspectRatio}`);
    }
    if (!ALLOWED_ORIENTATIONS.has(frame.orientation)) {
      errors.push(`INVALID_ORIENTATION:${frame.orientation}`);
    }
    if (typeof frame.aestheticsScore !== "number" || frame.aestheticsScore < 0 || frame.aestheticsScore > 1) {
      errors.push(`INVALID_AESTHETICS_SCORE:${frame.aestheticsScore}`);
    }
    if (typeof frame.sharpnessScore !== "number" || frame.sharpnessScore < 0 || frame.sharpnessScore > 1) {
      errors.push(`INVALID_SHARPNESS_SCORE:${frame.sharpnessScore}`);
    }
    if (!ALLOWED_SCENE_CATEGORIES.has(frame.sceneCategory)) {
      errors.push(`INVALID_SCENE_CATEGORY:${frame.sceneCategory}`);
    }
    if (!Array.isArray(frame.semanticTags) || frame.semanticTags.length < 1 || frame.semanticTags.length > 12) {
      errors.push("INVALID_SEMANTIC_TAGS");
    }
    if (
      !Array.isArray(frame.dominantPalette) ||
      frame.dominantPalette.length < 1 ||
      frame.dominantPalette.length > 6 ||
      !frame.dominantPalette.every((hex) => typeof hex === "string" && HEX_COLOR_RE.test(hex))
    ) {
      errors.push("INVALID_DOMINANT_PALETTE");
    }
    if (!frame.saliencyBox || typeof frame.saliencyBox !== "object") {
      errors.push("INVALID_SALIENCY_BOX");
    } else {
      for (const sk of Object.keys(frame.saliencyBox)) {
        if (!ALLOWED_SALIENCY_KEYS.has(sk)) errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:saliencyBox.${sk}`);
      }
      const { x, y, width, height } = frame.saliencyBox;
      if (
        typeof x !== "number" || x < 0 || x > 1 ||
        typeof y !== "number" || y < 0 || y > 1 ||
        typeof width !== "number" || width <= 0 || width > 1 ||
        typeof height !== "number" || height <= 0 || height > 1
      ) {
        errors.push("INVALID_SALIENCY_BOX_BOUNDS");
      }
    }
    if (typeof frame.clusterId !== "string" || !/^[a-z0-9_-]{1,32}$/.test(frame.clusterId)) {
      errors.push(`INVALID_CLUSTER_ID:${frame.clusterId}`);
    }
    if (typeof frame.isCulled !== "boolean") {
      errors.push("INVALID_IS_CULLED");
    }
    if (typeof frame.relativeStopLabel !== "string" || frame.relativeStopLabel.length === 0 || frame.relativeStopLabel.length > 48) {
      errors.push("INVALID_RELATIVE_STOP_LABEL");
    }
    if (typeof frame.capturedTimeBucket !== "string" || frame.capturedTimeBucket.length === 0 || frame.capturedTimeBucket.length > 32) {
      errors.push("INVALID_CAPTURED_TIME_BUCKET");
    }
    if (typeof frame.locked !== "boolean") {
      errors.push("INVALID_LOCKED_FLAG");
    }
    if (frame.manualGrade !== undefined) {
      const mg = frame.manualGrade;
      if (!mg || typeof mg !== "object" || Array.isArray(mg)) {
        errors.push("INVALID_MANUAL_GRADE");
      } else {
        for (const gk of Object.keys(mg)) {
          if (!ALLOWED_GRADE_KEYS.has(gk)) errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:manualGrade.${gk}`);
        }
        if (!Number.isInteger(mg.tempDeltaK) || mg.tempDeltaK < -2000 || mg.tempDeltaK > 2000) {
          errors.push("INVALID_MANUAL_GRADE_TEMP");
        }
      }
    }
    if (frame.toneProfile !== undefined) {
      const tp = frame.toneProfile;
      if (!tp || typeof tp !== "object" || Array.isArray(tp)) {
        errors.push("INVALID_TONE_PROFILE");
      } else {
        for (const tk of Object.keys(tp)) {
          if (!ALLOWED_TONE_PROFILE_KEYS.has(tk)) errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:toneProfile.${tk}`);
        }
        const { highlightRatio, midtoneRatio, shadowRatio, keyMood } = tp;
        if (
          typeof highlightRatio !== "number" || !Number.isFinite(highlightRatio) || highlightRatio < 0 || highlightRatio > 1 ||
          typeof midtoneRatio !== "number" || !Number.isFinite(midtoneRatio) || midtoneRatio < 0 || midtoneRatio > 1 ||
          typeof shadowRatio !== "number" || !Number.isFinite(shadowRatio) || shadowRatio < 0 || shadowRatio > 1 ||
          !ALLOWED_TONE_KEY_MOODS.has(keyMood)
        ) {
          errors.push("INVALID_TONE_PROFILE_VALUES");
        }
      }
    }
    if (frame.subjectCoverage !== undefined) {
      if (
        typeof frame.subjectCoverage !== "number" ||
        !Number.isFinite(frame.subjectCoverage) ||
        frame.subjectCoverage < 0 ||
        frame.subjectCoverage > 1
      ) {
        errors.push(`INVALID_SUBJECT_COVERAGE:${frame.subjectCoverage}`);
      }
    }
    if (frame.containsPortrait !== undefined && typeof frame.containsPortrait !== "boolean") {
      errors.push("INVALID_CONTAINS_PORTRAIT");
    }
    if (frame.ambientKeywords !== undefined) {
      if (!Array.isArray(frame.ambientKeywords) || frame.ambientKeywords.length > 4) {
        errors.push("INVALID_AMBIENT_KEYWORDS");
      } else {
        for (const kw of frame.ambientKeywords) {
          if (typeof kw !== "string") {
            errors.push("INVALID_AMBIENT_KEYWORDS");
          } else {
            scanTextForSensitiveContent(kw, "ambientKeywords", errors);
            if (kw.trim().length === 0 || kw.length > 24) {
              errors.push("INVALID_AMBIENT_KEYWORDS");
            }
          }
        }
      }
    }
    if (frame.localCaption !== undefined) {
      if (typeof frame.localCaption !== "string") {
        errors.push("INVALID_LOCAL_CAPTION");
      } else {
        scanTextForSensitiveContent(frame.localCaption, "localCaption", errors);
        if (frame.localCaption.trim().length === 0 || frame.localCaption.length > 80) {
          errors.push("INVALID_LOCAL_CAPTION");
        }
      }
    }
  }

  return Array.from(new Set(errors));
}

export function validateUpstreamAction(action) {
  const errors = [];
  if (!action || typeof action !== "object" || Array.isArray(action)) {
    return ["INVALID_ACTION_OBJECT"];
  }
  if ("sendDataModel" in action || "dataModel" in action) {
    errors.push("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN");
  }
  if (typeof action.threadId !== "string" || !action.threadId) errors.push("MISSING_THREAD_ID");
  if (typeof action.surfaceId !== "string" || !action.surfaceId) errors.push("MISSING_SURFACE_ID");
  const allowedActions = new Set(agUiSchema.$defs.upstreamUserAction.properties.actionId.enum);
  if (!allowedActions.has(action.actionId)) {
    errors.push(`UNKNOWN_ACTION_ID:${action.actionId}`);
  }
  if (action.timestamp !== undefined && (!Number.isInteger(action.timestamp) || action.timestamp < 0)) {
    errors.push("INVALID_TIMESTAMP_FORMAT");
  }
  return errors;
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

export function validateStreamEvents(events) {
  const errors = [];
  if (!Array.isArray(events) || events.length === 0) {
    return ["EMPTY_EVENT_STREAM"];
  }

  let expectedSeq = 1;
  const createdSurfaces = new Map(); // surfaceId -> { rootComponentId, deleted }
  const surfaceComponents = new Map(); // surfaceId -> Map<id, { compName, props }>
  const lockedCovers = new Map(); // surfaceId | "*" -> { assetToken, manualGrade? }
  const lockedAssets = new Map(); // assetToken -> { role?, manualGrade? }

  for (const ev of events) {
    if (!ev || typeof ev !== "object") {
      errors.push("INVALID_EVENT_OBJECT");
      continue;
    }

    if (!ALLOWED_AG_UI_TYPES.has(ev.type)) {
      errors.push(`UNKNOWN_AG_UI_EVENT:${ev.type}`);
    }

    // Strict contiguous 1-based seq (1, 2, 3, ...): catches both gaps (deleting frame 2) and non-monotonic seq
    if (!Number.isInteger(ev.seq)) {
      errors.push(`INVALID_SEQ:${ev.seq}`);
    } else if (ev.seq > expectedSeq) {
      errors.push(`SEQ_GAP_DETECTED:expected_${expectedSeq}_got_${ev.seq}`);
    } else if (ev.seq < expectedSeq) {
      errors.push(`NON_MONOTONIC_SEQ:expected_${expectedSeq}_got_${ev.seq}`);
    }
    expectedSeq = Number.isInteger(ev.seq) ? ev.seq + 1 : expectedSeq + 1;

    // Optional integer epoch-ms timestamp (reject ISO date strings)
    if (ev.timestamp !== undefined) {
      if (!Number.isInteger(ev.timestamp) || ev.timestamp < 0) {
        errors.push(`INVALID_TIMESTAMP_FORMAT:${typeof ev.timestamp}`);
      }
    }

    // Legacy STATE_DELTA.patches forbidden
    if ("patches" in ev) {
      errors.push("LEGACY_STATE_DELTA_PATCHES_FORBIDDEN");
    }

    if (ev.type === "STATE_DELTA") {
      if (!Array.isArray(ev.delta) || ev.delta.length === 0) {
        errors.push("INVALID_STATE_DELTA_ARRAY");
      } else {
        for (const op of ev.delta) {
          if (!op || typeof op !== "object" || !ALLOWED_JSON_PATCH_OPS.has(op.op) || typeof op.path !== "string" || !op.path.startsWith("/")) {
            errors.push("INVALID_RFC6902_PATCH_OP");
          }
        }
      }
    }

    if (ev.type === "TEXT_MESSAGE_CONTENT") {
      if (typeof ev.delta !== "string") {
        errors.push("INVALID_TEXT_MESSAGE_DELTA");
      }
    }

    if (ev.type === "STATE_SNAPSHOT" && ev.snapshot && typeof ev.snapshot === "object") {
      const snap = ev.snapshot;
      const snapSurfaceId = typeof snap.surfaceId === "string" ? snap.surfaceId : "*";
      if (snap.lockedAssets && typeof snap.lockedAssets === "object") {
        for (const [token, info] of Object.entries(snap.lockedAssets)) {
          if (info && typeof info === "object" && info.locked === true) {
            lockedAssets.set(token, info);
            if (info.role === "cover") {
              lockedCovers.set(snapSurfaceId, { assetToken: token, manualGrade: info.manualGrade });
            }
          }
        }
      }
    }

    if (ev.type === "CUSTOM") {
      if (!ALLOWED_CUSTOM_NAMES.has(ev.name)) {
        errors.push(`UNKNOWN_CUSTOM_NAMESPACE:${ev.name}`);
        continue;
      }

      if (ev.name === "foliozero.a2ui.v1") {
        const msg = ev.value || {};
        const keys = Object.keys(msg);
        if (keys.length !== 1) {
          errors.push("A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY");
          continue;
        }
        const kind = keys[0];
        if (LEGACY_A2UI_ENVELOPES.has(kind)) {
          errors.push(`LEGACY_A2UI_ENVELOPE_FORBIDDEN:${kind}`);
          continue;
        }
        if (!ALLOWED_A2UI_ENVELOPES.has(kind)) {
          errors.push(`UNKNOWN_A2UI_ENVELOPE:${kind}`);
          continue;
        }

        if (kind === "createSurface") {
          const cs = msg.createSurface || {};
          if (!cs.surfaceId || typeof cs.surfaceId !== "string") {
            errors.push("MISSING_SURFACE_ID");
          }
          if (cs.catalogId !== a2uiCatalog.catalogId) {
            errors.push(`CATALOG_ID_MISMATCH:${cs.catalogId}`);
          }
          if (cs.sendDataModel === true) {
            errors.push("FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN");
          }
          if (!cs.rootComponentId || typeof cs.rootComponentId !== "string") {
            errors.push(`MISSING_ROOT_COMPONENT:${cs.surfaceId ?? "unknown"}`);
          } else if (cs.surfaceId) {
            createdSurfaces.set(cs.surfaceId, {
              rootComponentId: cs.rootComponentId,
              deleted: false,
            });
          }
        } else if (kind === "updateComponents") {
          const { surfaceId, components } = msg.updateComponents || {};
          if (!surfaceId || !Array.isArray(components) || components.length === 0) {
            errors.push("INVALID_UPDATE_COMPONENTS");
            continue;
          }
          const map = surfaceComponents.get(surfaceId) ?? new Map();
          const lockedCover = lockedCovers.get(surfaceId) ?? lockedCovers.get("*");

          for (const node of components) {
            const compNames = Object.keys(node.component || {});
            if (compNames.length !== 1) {
              errors.push(`INVALID_COMPONENT_WRAPPER:${node.id}`);
              continue;
            }
            const compName = compNames[0];
            if (HOST_CHROME_SET.has(compName)) {
              errors.push(`HOST_CHROME_FORBIDDEN_IN_CATALOG:${compName}`);
              continue;
            }
            const specDef = CATALOG_COMPONENTS[compName];
            if (!specDef) {
              errors.push(`UNKNOWN_A2UI_COMPONENT:${compName}`);
              continue;
            }
            const props = node.component[compName] || {};
            for (const reqProp of specDef.requiredProps) {
              if (!(reqProp in props)) {
                errors.push(`MISSING_REQUIRED_PROP:${compName}.${reqProp}`);
              }
            }
            if (typeof props.assetToken === "string" && !ALLOWED_ASSET_TOKEN.test(props.assetToken)) {
              errors.push(`INVALID_ASSET_TOKEN:${props.assetToken}`);
            }

            // Guard against overwriting a locked HeroSpread cover
            if (compName === "HeroSpread") {
              if (lockedCover) {
                if (props.assetToken !== lockedCover.assetToken || props.locked === false) {
                  errors.push(`LOCKED_FRAME_OVERWRITE_FORBIDDEN:${lockedCover.assetToken}`);
                }
              } else if (props.locked === true && typeof props.assetToken === "string") {
                lockedCovers.set(surfaceId, { assetToken: props.assetToken });
              }
            }

            map.set(node.id, { compName, props });
          }
          surfaceComponents.set(surfaceId, map);
        } else if (kind === "updateDataModel") {
          const { surfaceId, path: ptr, value } = msg.updateDataModel || {};
          if (!surfaceId || typeof ptr !== "string" || !ptr.startsWith("/")) {
            errors.push(`INVALID_JSON_POINTER:${ptr}`);
            continue;
          }
          if (ptr === "/frames" && Array.isArray(value)) {
            for (const frame of value) {
              if (!ALLOWED_ASSET_TOKEN.test(frame?.assetToken || "")) {
                errors.push(`INVALID_ASSET_TOKEN:${frame?.assetToken}`);
              }
              const lockInfo = lockedAssets.get(frame?.assetToken);
              if (lockInfo) {
                if (frame.locked === false) {
                  errors.push(`LOCKED_FRAME_OVERWRITE_FORBIDDEN:${frame.assetToken}`);
                }
                if (lockInfo.manualGrade && !gradesEqual(lockInfo.manualGrade, frame.manualGrade)) {
                  errors.push(`LOCKED_FRAME_OVERWRITE_FORBIDDEN:${frame.assetToken}.manualGrade`);
                }
              }
            }
          }
          if (ptr === "/layoutMeta" && value && typeof value === "object") {
            const lockedCover = lockedCovers.get(surfaceId) ?? lockedCovers.get("*");
            if (lockedCover) {
              if (value.preservedCoverToken && value.preservedCoverToken !== lockedCover.assetToken) {
                errors.push(`LOCKED_FRAME_OVERWRITE_FORBIDDEN:${lockedCover.assetToken}`);
              }
              if (
                lockedCover.manualGrade &&
                value.preservedManualGrade &&
                !gradesEqual(lockedCover.manualGrade, value.preservedManualGrade)
              ) {
                errors.push(`LOCKED_FRAME_OVERWRITE_FORBIDDEN:${lockedCover.assetToken}.manualGrade`);
              }
            }
          }
        } else if (kind === "deleteSurface") {
          const { surfaceId } = msg.deleteSurface || {};
          if (!surfaceId) {
            errors.push("MISSING_SURFACE_ID");
          } else if (createdSurfaces.has(surfaceId)) {
            createdSurfaces.get(surfaceId).deleted = true;
          }
        }
      }
    }
  }

  // Post-stream surface integrity checks: explicit root existence & no dangling children refs
  for (const [surfaceId, meta] of createdSurfaces.entries()) {
    if (meta.deleted) continue;
    const map = surfaceComponents.get(surfaceId);
    if (!map || !map.has(meta.rootComponentId)) {
      errors.push(`MISSING_ROOT_COMPONENT:${surfaceId}.${meta.rootComponentId}`);
      continue;
    }
    for (const [id, entry] of map.entries()) {
      if (Array.isArray(entry.props?.children)) {
        for (const cid of entry.props.children) {
          if (!map.has(cid)) {
            errors.push(`DANGLING_CHILD_REF:${id}->${cid}`);
          }
        }
      }
    }
  }

  return Array.from(new Set(errors));
}

export function stripCodeComments(source) {
  return source.replace(/"(?:\\.|[^"\\])*"|\/\*[\s\S]*?\*\/|\/\/[^\n]*/g, (match) =>
    match.startsWith('"') ? match : "",
  );
}

export function extractSwiftStringCollection(source, identifier) {
  const cleaned = stripCodeComments(source);
  const re = new RegExp(
    `\\b(?:let|var)\\s+${identifier}\\b[^=]*=\\s*(?:(?:Set|Array)\\s*\\(\\s*)?\\[([\\s\\S]*?)\\]`,
  );
  const match = cleaned.match(re);
  if (!match) return null;
  return [...match[1].matchAll(/"([^"]+)"/g)].map((x) => x[1]);
}

function diffRegistrySets(targetLabel, constLabel, specNames, codeNames) {
  const errors = [];
  if (!codeNames) {
    errors.push(`${targetLabel} missing constant: ${constLabel}`);
    return errors;
  }
  const specSet = new Set(specNames);
  const codeSet = new Set();
  for (const name of codeNames) {
    if (codeSet.has(name)) {
      errors.push(`${targetLabel} ${constLabel} has duplicate item: ${name}`);
    }
    codeSet.add(name);
  }
  for (const s of specSet) {
    if (!codeSet.has(s)) errors.push(`${targetLabel} ${constLabel} missing spec item: ${s}`);
  }
  for (const c of codeSet) {
    if (!specSet.has(c)) errors.push(`${targetLabel} ${constLabel} has undeclared extra item: ${c}`);
  }
  return errors;
}

export function validateSwiftCatalogRegistry(swiftSource, catalog = a2uiCatalog) {
  const hostChromeNames = catalog.hostChromeExcludedFromCatalog.map((x) => x.name);
  return [
    ...diffRegistrySets(
      "iOS CatalogRegistry",
      "a2uiEditorialComponents",
      Object.keys(catalog.editorialComponents),
      extractSwiftStringCollection(swiftSource, "a2uiEditorialComponents"),
    ),
    ...diffRegistrySets(
      "iOS CatalogRegistry",
      "hostChromeExcluded",
      hostChromeNames,
      extractSwiftStringCollection(swiftSource, "hostChromeExcluded"),
    ),
  ];
}

function main() {
  const failures = [];

  // 1. Verify all 4 schemas & Host Chrome / Editorial Catalog disjointness
  for (const hc of HOST_CHROME_SET) {
    if (CATALOG_COMPONENTS[hc]) {
      failures.push(`Host chrome component leaked into model catalog: ${hc}`);
    }
  }
  if (a2uiCatalog.catalogId !== "foliozero.editorial.v1") {
    failures.push(`Unexpected catalogId: ${a2uiCatalog.catalogId}`);
  }
  if (Object.keys(CATALOG_COMPONENTS).length !== 7 || HOST_CHROME_SET.size !== 5) {
    failures.push("Expected 7 editorial components and 5 excluded host chrome components");
  }
  if (agUiSchema.properties.timestamp?.type !== "integer" || agUiSchema.required.includes("timestamp")) {
    failures.push("ag-ui-events.schema.json timestamp must be optional integer epoch ms");
  }
  if ("patches" in agUiSchema.properties) {
    failures.push("ag-ui-events.schema.json must use RFC 6902 delta instead of patches");
  }
  if (privacySchema.additionalProperties !== false || !privacySchema.required.includes("userConfirmedAudit")) {
    failures.push("privacy-payload.schema.json core invariants missing");
  }
  if (gradingSchema.properties.algorithm?.const !== "deterministic_group_grade_sync") {
    failures.push("grading-math.schema.json core invariants missing");
  }
  console.log(
    `[OK] 4 Schemas verified: ${Object.keys(CATALOG_COMPONENTS).length} editorial components, ${HOST_CHROME_SET.size} host-chrome excluded (${a2uiCatalog.catalogId}).`,
  );

  // 2. Validate Kyoto golden outbound privacy payload & grading math consistency
  const kyotoInput = readJson("fixtures/golden/kyoto-citywalk-input.json");
  const privacyErrs = validatePrivacyPayload(kyotoInput);
  if (privacyErrs.length) {
    failures.push(`fixtures/golden/kyoto-citywalk-input.json: ${privacyErrs.join(", ")}`);
  } else {
    const gradePlan = computeGroupGradePlan(
      kyotoInput.frames,
      "asset://kyoto_citywalk_01/kyoto_alley_hero",
    );
    const hasNightExcluded = gradePlan.excluded.some(
      (e) => e.assetToken.endsWith("/lantern_rain_night") && e.reasonCode === "AUTO_EXCLUDED_NIGHT_SCENE",
    );
    if (!hasNightExcluded || gradePlan.targets.length !== 2) {
      failures.push("Kyoto grading math check failed: expected 2 daylight/golden_hour targets and night_scene auto-excluded");
    } else {
      console.log(
        `[OK] Privacy payload & grading engine verified (0 raw bytes, ${kyotoInput.frames.length} frames, ${gradePlan.targets.length} sync targets, night_scene auto-excluded).`,
      );
    }
  }

  // 3. Validate golden AG-UI 1.0 + A2UI v1.0 sessions (initial curation + Patch-in-Place relayout)
  for (const file of [
    "fixtures/golden/kyoto-citywalk-session.jsonl",
    "fixtures/golden/kyoto-relayout-patch.jsonl",
  ]) {
    const lines = fs.readFileSync(path.join(ROOT, file), "utf8").trim().split("\n");
    const events = lines.map((l) => JSON.parse(l));
    const errs = validateStreamEvents(events);
    if (errs.length) {
      failures.push(`${file}: ${errs.join(", ")}`);
    } else {
      console.log(`[OK] Golden session verified: ${file} (${events.length} contiguous events)`);
    }
  }

  // 4. Verify all 10+ chaos / security violations are deterministically blocked
  const chaos = readJson("fixtures/chaos/violations.json");
  let totalChaosCases = 0;

  for (const c of chaos.privacyViolations ?? []) {
    totalChaosCases += 1;
    const errs = validatePrivacyPayload(c.payload);
    if (!errs.some((e) => e.startsWith(c.expectedError))) {
      failures.push(`Chaos privacy case '${c.name}' missed '${c.expectedError}', got: ${errs.join(", ")}`);
    } else {
      console.log(`[OK] Chaos blocked: ${c.name} -> ${c.expectedError}`);
    }
  }

  for (const c of chaos.streamViolations ?? []) {
    totalChaosCases += 1;
    const errs = validateStreamEvents(c.events);
    if (!errs.some((e) => e.startsWith(c.expectedError))) {
      failures.push(`Chaos stream case '${c.name}' missed '${c.expectedError}', got: ${errs.join(", ")}`);
    } else {
      console.log(`[OK] Chaos blocked: ${c.name} -> ${c.expectedError}`);
    }
  }

  for (const c of chaos.actionViolations ?? []) {
    totalChaosCases += 1;
    const errs = validateUpstreamAction(c.action);
    if (!errs.some((e) => e.startsWith(c.expectedError))) {
      failures.push(`Chaos action case '${c.name}' missed '${c.expectedError}', got: ${errs.join(", ")}`);
    } else {
      console.log(`[OK] Chaos blocked: ${c.name} -> ${c.expectedError}`);
    }
  }

  if (totalChaosCases < 10) {
    failures.push(`Expected at least 10 chaos violation cases, found ${totalChaosCases}`);
  }

  // 5. Cross-layer registry diff check: spec/a2ui-catalog.v1.json <-> apps/server/src/catalog.ts
  const serverCatalogPath = path.join(ROOT, "apps/server/src/catalog.ts");
  if (fs.existsSync(serverCatalogPath)) {
    const src = stripCodeComments(fs.readFileSync(serverCatalogPath, "utf8"));
    const extractArray = (constName) => {
      const m = src.match(new RegExp(`export const ${constName}\\s*=\\s*\\[([\\s\\S]*?)\\]`));
      if (!m) return null;
      return [...m[1].matchAll(/"([^"]+)"/g)].map((x) => x[1]);
    };
    const serverDiffs = [
      ...diffRegistrySets(
        "Server",
        "A2UI_EDITORIAL_COMPONENTS",
        Object.keys(a2uiCatalog.editorialComponents),
        extractArray("A2UI_EDITORIAL_COMPONENTS"),
      ),
      ...diffRegistrySets(
        "Server",
        "HOST_CHROME_EXCLUDED",
        Array.from(HOST_CHROME_SET),
        extractArray("HOST_CHROME_EXCLUDED"),
      ),
    ];
    if (serverDiffs.length > 0) {
      failures.push(...serverDiffs);
    } else {
      console.log("[OK] Cross-layer registry diff clean: spec/a2ui-catalog.v1.json <-> apps/server/src/catalog.ts");
    }
  } else {
    failures.push("Missing apps/server/src/catalog.ts");
  }

  // 6. Cross-layer registry diff check: spec/a2ui-catalog.v1.json <-> apps/ios/FolioZeroKit/Sources/FolioZeroKit/CatalogRegistry.swift
  const iosCatalogRelPath = "apps/ios/FolioZeroKit/Sources/FolioZeroKit/CatalogRegistry.swift";
  const iosCatalogPath = path.join(ROOT, iosCatalogRelPath);
  if (fs.existsSync(iosCatalogPath)) {
    const swiftSource = fs.readFileSync(iosCatalogPath, "utf8");
    const iosDiffs = validateSwiftCatalogRegistry(swiftSource, a2uiCatalog);
    if (iosDiffs.length > 0) {
      failures.push(...iosDiffs);
    } else {
      console.log(`[OK] Cross-layer registry diff clean: spec/a2ui-catalog.v1.json <-> ${iosCatalogRelPath}`);
    }
  } else {
    console.log(
      `[INFO] iOS registry pending integration (${iosCatalogRelPath} not found yet; auto-enforcement enabled once present).`,
    );
  }

  if (failures.length > 0) {
    console.error("\n[FAILED] Spec validation errors:");
    for (const f of failures) console.error(" -", f);
    process.exit(1);
  }
  console.log(`\nALL_FOLIOZERO_SPEC_AND_CHAOS_CHECKS_PASSED (${totalChaosCases} chaos cases blocked)`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
