import { z } from "zod";

const OPAQUE_ASSET_TOKEN_RE = /^asset:\/\/[a-z0-9_-]+\/[a-z0-9_-]+$/;
const FORBIDDEN_BINARY_PATTERNS = [
  /data:image\//i,
  /;base64,/i,
  /^\/9j\//,
  /^iVBORw0KGgo/,
];

const AttributeValueSchema = z.union([
  z.number().finite(),
  z.boolean(),
  z.string().max(80),
]);

export const PrivacyItemSchema = z
  .object({
    assetToken: z
      .string()
      .regex(OPAQUE_ASSET_TOKEN_RE, "INVALID_ASSET_TOKEN: must match asset://<batch>/<item>"),
    label: z.string().min(1).max(64),
    attributes: z
      .record(z.string().min(1).max(40), AttributeValueSchema)
      .refine((obj) => Object.keys(obj).length >= 1 && Object.keys(obj).length <= 16, {
        message: "INVALID_ATTRIBUTES_COUNT",
      }),
    riskNotes: z.array(z.string().max(64)).max(5).optional().default([]),
  })
  .strict();

export const PrivacyPayloadSchema = z
  .object({
    batchId: z.string().regex(/^[a-z0-9_-]{3,40}$/),
    modeHint: z.enum(["auto", "compare_screenshots", "cull_burst_photos"]),
    userConfirmedRedaction: z.literal(true, {
      errorMap: () => ({ message: "REDACTION_NOT_CONFIRMED" }),
    }),
    userGoal: z.string().max(160).optional(),
    items: z.array(PrivacyItemSchema).min(2).max(40),
  })
  .strict();

export type PrivacyItem = z.infer<typeof PrivacyItemSchema>;
export type PrivacyPayload = z.infer<typeof PrivacyPayloadSchema>;

export interface PrivacyAudit {
  rawImageBytes: 0;
  structuredPayloadBytes: number;
  itemCount: number;
}

export type FirewallResult =
  | { ok: true; payload: PrivacyPayload; audit: PrivacyAudit }
  | { ok: false; code: string; details: string[] };

export function inspectPrivacyPayload(rawBody: unknown, rawByteLength?: number): FirewallResult {
  // 1. Hard scan for forbidden binary/base64 smuggling before full schema parsing
  let serialized = "";
  try {
    serialized = JSON.stringify(rawBody ?? {});
  } catch {
    return { ok: false, code: "INVALID_JSON_BODY", details: ["Unable to serialize payload"] };
  }

  for (const re of FORBIDDEN_BINARY_PATTERNS) {
    if (re.test(serialized)) {
      return {
        ok: false,
        code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT",
        details: ["Detected forbidden image/base64 data URI in outbound payload."],
      };
    }
  }

  // 2. Strict schema check (rejects unknown fields like rawOcrText, unredactedText, rawImage)
  const parsed = PrivacyPayloadSchema.safeParse(rawBody);
  if (!parsed.success) {
    const details = parsed.error.issues.map((i) => `${i.path.join(".") || "root"}: ${i.message}`);
    const firstMsg = parsed.error.issues[0]?.message ?? "";
    let code = "PRIVACY_SCHEMA_VIOLATION";
    if (firstMsg.includes("REDACTION_NOT_CONFIRMED")) code = "REDACTION_NOT_CONFIRMED";
    else if (firstMsg.includes("INVALID_ASSET_TOKEN")) code = "INVALID_ASSET_TOKEN";
    else if (parsed.error.issues.some((i) => i.code === "unrecognized_keys")) {
      code = "UNKNOWN_OR_FORBIDDEN_KEY";
    }
    return { ok: false, code, details };
  }

  return {
    ok: true,
    payload: parsed.data,
    audit: {
      rawImageBytes: 0,
      structuredPayloadBytes: rawByteLength ?? Buffer.byteLength(serialized, "utf8"),
      itemCount: parsed.data.items.length,
    },
  };
}
