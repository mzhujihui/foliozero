import { z } from "zod";

const OPAQUE_ASSET_TOKEN_RE = /^asset:\/\/[a-z0-9_-]+\/[a-z0-9_-]+$/;
const HEX_COLOR_RE = /^#[0-9A-Fa-f]{6}$/;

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

const SENSITIVE_TEXT_FIELDS = new Set(["narrativeAnchor", "ambientKeywords", "localCaption"]);

const FORBIDDEN_GPS_KEYS = new Set([
  "lat",
  "lng",
  "latitude",
  "longitude",
  "gps",
  "coordinates",
  "exactLocation",
]);

const FORBIDDEN_PII_KEYS = new Set([
  "phone",
  "email",
  "idNumber",
  "rawOcrText",
]);

const FORBIDDEN_IMAGE_KEYS = new Set([
  "rawImage",
  "imageBytes",
  "imageBase64",
  "base64",
  "pixelBuffer",
]);

export const SaliencyBoxSchema = z
  .object({
    x: z.number().min(0).max(1),
    y: z.number().min(0).max(1),
    width: z.number().gt(0).max(1),
    height: z.number().gt(0).max(1),
  })
  .strict();

export const ManualGradeSchema = z
  .object({
    tempDeltaK: z.number().int().min(-2000).max(2000),
    contrast: z.number().min(-1).max(1),
    fade: z.number().min(0).max(1),
    grain: z.number().min(0).max(1),
    exposureEv: z.number().min(-3).max(3).optional(),
  })
  .strict();

export const ToneKeyMoodSchema = z.enum([
  "high_key",
  "balanced",
  "low_key",
  "high_contrast",
]);

export const ToneProfileSchema = z
  .object({
    highlightRatio: z.number().min(0).max(1),
    midtoneRatio: z.number().min(0).max(1),
    shadowRatio: z.number().min(0).max(1),
    keyMood: ToneKeyMoodSchema,
  })
  .strict();

export const NegativeSpaceZoneSchema = z.enum([
  "top_left",
  "top_center",
  "top_right",
  "middle_left",
  "middle_right",
  "bottom_left",
  "bottom_center",
  "bottom_right",
]);

export const SubjectGroupScaleSchema = z.enum([
  "none",
  "solo",
  "duo_trio",
  "group",
]);

export const SemanticFrameSchema = z
  .object({
    assetToken: z
      .string()
      .regex(OPAQUE_ASSET_TOKEN_RE, "INVALID_ASSET_TOKEN: must match asset://<tripId>/<frameId>"),
    aspectRatio: z.number().gt(0).max(10),
    orientation: z.enum(["portrait", "landscape", "square"]),
    aestheticsScore: z.number().min(0).max(1),
    sharpnessScore: z.number().min(0).max(1),
    sceneCategory: z.enum(["daylight", "golden_hour", "night_scene", "indoor", "portrait"]),
    semanticTags: z.array(z.string().min(1).max(32)).min(1).max(12),
    dominantPalette: z.array(z.string().regex(HEX_COLOR_RE)).min(1).max(6),
    saliencyBox: SaliencyBoxSchema,
    clusterId: z.string().regex(/^[a-z0-9_-]{1,32}$/),
    isCulled: z.boolean(),
    cullReason: z.string().max(64).optional(),
    relativeStopLabel: z.string().min(1).max(48),
    capturedTimeBucket: z.string().min(1).max(32),
    locked: z.boolean(),
    manualGrade: ManualGradeSchema.optional(),
    toneProfile: ToneProfileSchema.optional(),
    subjectCoverage: z.number().min(0).max(1).optional(),
    containsPortrait: z.boolean().optional(),
    ambientKeywords: z.array(z.string().trim().min(1).max(24)).max(4).optional(),
    localCaption: z.string().trim().min(1).max(80).optional(),
    negativeSpaceZones: z.array(NegativeSpaceZoneSchema).max(4).optional(),
    supportsPersonMatte: z.boolean().optional(),
    containsPet: z.boolean().optional(),
    groupScale: SubjectGroupScaleSchema.optional(),
    headroomRatio: z.number().min(0).max(1).optional(),
  })
  .strict();

export const NarrativeStyleSchema = z.enum([
  "editorial_classic",
  "minimal_whitespace",
  "cinematic_contact",
  "architectural_zine",
]);

export const PrivacyPayloadSchema = z
  .object({
    tripId: z.string().regex(/^[a-z0-9_-]{3,40}$/),
    userConfirmedAudit: z.literal(true, {
      errorMap: () => ({ message: "AUDIT_NOT_CONFIRMED" }),
    }),
    editorialGoal: z.string().max(200).optional(),
    narrativeAnchor: z.string().trim().min(1).max(64).optional(),
    narrativeStyle: NarrativeStyleSchema.optional(),
    frames: z.array(SemanticFrameSchema).min(1).max(60),
  })
  .strict();

export type ToneKeyMood = z.infer<typeof ToneKeyMoodSchema>;
export type ToneProfile = z.infer<typeof ToneProfileSchema>;
export type NegativeSpaceZone = z.infer<typeof NegativeSpaceZoneSchema>;
export type SubjectGroupScale = z.infer<typeof SubjectGroupScaleSchema>;
export type ManualGrade = z.infer<typeof ManualGradeSchema>;
export type SemanticFrame = z.infer<typeof SemanticFrameSchema>;
export type NarrativeStyle = z.infer<typeof NarrativeStyleSchema>;
export type PrivacyPayload = z.infer<typeof PrivacyPayloadSchema>;

export interface PrivacyAudit {
  rawImageBytes: 0;
  structuredPayloadBytes: number;
  frameCount: number;
  eligibleFrameCount: number;
  culledFrameCount: number;
}

export type FirewallResult =
  | { ok: true; payload: PrivacyPayload; audit: PrivacyAudit }
  | { ok: false; code: string; details: string[] };

interface RecursiveScanHit {
  code: string;
  detail: string;
}

function scanSensitiveText(
  text: string,
  pathLabel: string,
  strictPiiAndGps: boolean,
): RecursiveScanHit | null {
  for (const re of FORBIDDEN_BINARY_PATTERNS) {
    if (re.test(text)) {
      return {
        code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT",
        detail: `${pathLabel}: detected forbidden image/base64 data URI.`,
      };
    }
  }
  if (strictPiiAndGps) {
    for (const re of FORBIDDEN_GPS_TEXT_PATTERNS) {
      if (re.test(text)) {
        return {
          code: "FORBIDDEN_GPS_COORDINATES",
          detail: `${pathLabel}: detected raw GPS coordinates inside text field.`,
        };
      }
    }
    for (const re of FORBIDDEN_PII_TEXT_PATTERNS) {
      if (re.test(text)) {
        return {
          code: "FORBIDDEN_PII_OR_RAW_OCR",
          detail: `${pathLabel}: detected forbidden PII (phone/email/ID/URL) inside text field.`,
        };
      }
    }
  }
  return null;
}

function scanForbidden(
  value: unknown,
  pathLabel = "root",
  strictPiiAndGps = false,
): RecursiveScanHit | null {
  if (typeof value === "string") {
    return scanSensitiveText(value, pathLabel, strictPiiAndGps);
  }

  if (!value || typeof value !== "object") return null;

  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i += 1) {
      const hit = scanForbidden(value[i], `${pathLabel}[${i}]`, strictPiiAndGps);
      if (hit) return hit;
    }
    return null;
  }

  for (const [key, val] of Object.entries(value as Record<string, unknown>)) {
    const childPath = `${pathLabel}.${key}`;
    if (FORBIDDEN_IMAGE_KEYS.has(key)) {
      return {
        code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT",
        detail: `${childPath}: forbidden raw image key '${key}'.`,
      };
    }
    if (FORBIDDEN_GPS_KEYS.has(key)) {
      return {
        code: "FORBIDDEN_GPS_COORDINATES",
        detail: `${childPath}: forbidden raw GPS coordinate key '${key}'.`,
      };
    }
    if (FORBIDDEN_PII_KEYS.has(key)) {
      return {
        code: "FORBIDDEN_PII_OR_RAW_OCR",
        detail: `${childPath}: forbidden raw PII/OCR key '${key}'.`,
      };
    }
    const nested = scanForbidden(val, childPath, strictPiiAndGps || SENSITIVE_TEXT_FIELDS.has(key));
    if (nested) return nested;
  }

  return null;
}

export function containsForbiddenBinaryOrGps(value: unknown): RecursiveScanHit | null {
  return scanForbidden(value, "root");
}

export function inspectPrivacyPayload(rawBody: unknown, rawByteLength?: number): FirewallResult {
  let serialized = "";
  try {
    serialized = JSON.stringify(rawBody ?? {});
  } catch {
    return { ok: false, code: "INVALID_JSON_BODY", details: ["Unable to serialize payload"] };
  }

  const forbiddenHit = scanForbidden(rawBody);
  if (forbiddenHit) {
    return {
      ok: false,
      code: forbiddenHit.code,
      details: [forbiddenHit.detail],
    };
  }

  const parsed = PrivacyPayloadSchema.safeParse(rawBody);
  if (!parsed.success) {
    const details = parsed.error.issues.map((i) => `${i.path.join(".") || "root"}: ${i.message}`);
    const firstMsg = parsed.error.issues[0]?.message ?? "";
    let code = "PRIVACY_SCHEMA_VIOLATION";
    if (parsed.error.issues.some((i) => i.message.includes("AUDIT_NOT_CONFIRMED"))) {
      code = "AUDIT_NOT_CONFIRMED";
    } else if (parsed.error.issues.some((i) => i.message.includes("INVALID_ASSET_TOKEN"))) {
      code = "INVALID_ASSET_TOKEN";
    } else if (parsed.error.issues.some((i) => i.code === "unrecognized_keys")) {
      code = "UNKNOWN_OR_FORBIDDEN_KEY";
    } else if (firstMsg.includes("INVALID_ASSET_TOKEN")) {
      code = "INVALID_ASSET_TOKEN";
    }
    return { ok: false, code, details };
  }

  const eligibleFrameCount = parsed.data.frames.filter((f) => !f.isCulled).length;
  const culledFrameCount = parsed.data.frames.length - eligibleFrameCount;

  return {
    ok: true,
    payload: parsed.data,
    audit: {
      rawImageBytes: 0,
      structuredPayloadBytes: rawByteLength ?? Buffer.byteLength(serialized, "utf8"),
      frameCount: parsed.data.frames.length,
      eligibleFrameCount,
      culledFrameCount,
    },
  };
}
