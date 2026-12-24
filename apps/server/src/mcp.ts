import type { Hono } from "hono";
import {
  normalizeAndVerifyFreeformArtboard,
  normalizeAndVerifyFreeformArtboardDeck,
} from "./artboard-schema.js";
import { A2UI_NAMESPACE, ARTBOARD_NAMESPACE } from "./catalog.js";
import { containsForbiddenBinaryOrGps, inspectPrivacyPayload } from "./privacy-firewall.js";
import { projectEditorialSurface } from "./projector.js";
import { DeterministicFakeCurator, type FolioCurator } from "./provider.js";

export const MCP_PROTOCOL_VERSION = "2025-03-26";
const SUPPORTED_PROTOCOL_VERSIONS = new Set(["2025-03-26", "2024-11-05"]);

interface JsonRpcRequest {
  jsonrpc: "2.0";
  id?: string | number | null;
  method: string;
  params?: Record<string, unknown>;
}

interface JsonRpcSuccess {
  jsonrpc: "2.0";
  id: string | number | null;
  result: unknown;
}

interface JsonRpcError {
  jsonrpc: "2.0";
  id: string | number | null;
  error: {
    code: number;
    message: string;
    data?: unknown;
  };
}

const MCP_TOOLS = [
  {
    name: "curate_folio",
    title: "Curate Zero-Raw-Image Editorial Folio (A2UI v1.0)",
    description:
      "Curate a photo sequence into a projected A2UI v1.0 editorial surface and deterministic group grading strategy using FolioZero's zero-raw-image privacy firewall. Honestly returns an empty state when all frames are culled rather than fabricating a fake cover.",
    inputSchema: {
      type: "object",
      required: ["tripId", "userConfirmedAudit", "frames"],
      properties: {
        tripId: { type: "string", pattern: "^[a-z0-9_-]{3,40}$" },
        userConfirmedAudit: { type: "boolean", const: true },
        editorialGoal: { type: "string", maxLength: 200 },
        narrativeAnchor: { type: "string", minLength: 1, maxLength: 64 },
        narrativeStyle: {
          type: "string",
          enum: [
            "editorial_classic",
            "minimal_whitespace",
            "cinematic_contact",
            "architectural_zine",
          ],
        },
        frames: {
          type: "array",
          minItems: 1,
          maxItems: 60,
          items: { type: "object" },
        },
      },
      additionalProperties: false,
    },
    annotations: {
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false,
    },
  },
  {
    name: "curate_artboard",
    title: "Curate Free-Form Zero-Pixel Artboard (foliozero.artboard/1.0)",
    description:
      "Generate an unrestricted, free-form `foliozero.artboard/1.0` graphic artboard node tree (`rect`, `ellipse`, `line`, `path`, `text`, `photo`, `group`, `use`) directly from zero-raw-image semantic photo summaries without preset scene templates.",
    inputSchema: {
      type: "object",
      required: ["tripId", "userConfirmedAudit", "frames"],
      properties: {
        tripId: { type: "string", pattern: "^[a-z0-9_-]{3,40}$" },
        userConfirmedAudit: { type: "boolean", const: true },
        editorialGoal: { type: "string", maxLength: 200 },
        narrativeAnchor: { type: "string", minLength: 1, maxLength: 64 },
        frames: {
          type: "array",
          minItems: 1,
          maxItems: 60,
          items: { type: "object" },
        },
      },
      additionalProperties: false,
    },
    annotations: {
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false,
    },
  },
  {
    name: "curate_artboard_deck",
    title: "Curate Multi-Page Free-Form Zine Deck (foliozero.artboard-deck/1.0)",
    description:
      "Generate an unrestricted multi-page 3:4 (`1200x1600`) `foliozero.artboard-deck/1.0` visual zine (`pages: [ArtboardDocument]` + bespoke social `post`) directly from zero-raw-image semantic photo summaries without fixed slide templates.",
    inputSchema: {
      type: "object",
      required: ["tripId", "userConfirmedAudit", "frames"],
      properties: {
        tripId: { type: "string", pattern: "^[a-z0-9_-]{3,40}$" },
        userConfirmedAudit: { type: "boolean", const: true },
        editorialGoal: { type: "string", maxLength: 200 },
        narrativeAnchor: { type: "string", minLength: 1, maxLength: 64 },
        frames: {
          type: "array",
          minItems: 1,
          maxItems: 60,
          items: { type: "object" },
        },
      },
      additionalProperties: false,
    },
    annotations: {
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false,
    },
  },
  {
    name: "inspect_privacy_payload",
    title: "Inspect Zero-Raw-Image Privacy Firewall",
    description:
      "Audit any candidate outbound payload against FolioZero's zero-raw-image privacy contract. Blocks raw image bytes, base64 data URIs, raw GPS coordinates, PII/raw OCR fields, non-opaque asset tokens, and unconfirmed audits.",
    inputSchema: {
      type: "object",
      required: ["payload"],
      properties: {
        payload: {
          type: "object",
          description: "Candidate outbound payload to audit.",
          additionalProperties: true,
        },
      },
      additionalProperties: false,
    },
    annotations: {
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false,
    },
  },
] as const;

function jsonRpcError(
  id: string | number | null,
  code: number,
  message: string,
  data?: unknown,
): JsonRpcError {
  return {
    jsonrpc: "2.0",
    id,
    error: data === undefined ? { code, message } : { code, message, data },
  };
}

function jsonRpcSuccess(id: string | number | null, result: unknown): JsonRpcSuccess {
  return {
    jsonrpc: "2.0",
    id,
    result,
  };
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function describeBlockReason(code: string, details: string[]): string {
  switch (code) {
    case "FORBIDDEN_IMAGE_OR_RAW_CONTENT":
      return "检测到禁止外发的图片二进制或 base64 数据 URI，零原图隐私防火墙已拦截。";
    case "FORBIDDEN_GPS_COORDINATES":
      return "检测到原始 GPS 经纬度或精确位置字段，FolioZero 仅允许相对站点标签（relativeStopLabel），已拦截。";
    case "FORBIDDEN_PII_OR_RAW_OCR":
      return "检测到原始个人敏感信息（phone/email/idNumber/rawOcrText），已拦截。";
    case "UNKNOWN_OR_FORBIDDEN_KEY":
      return `载荷包含未在协议白名单中声明的字段：${details.join("; ")}`;
    case "INVALID_ASSET_TOKEN":
      return "assetToken 必须为不透明引用格式 asset://<tripId>/<frameId>，禁止泄露本地文件路径。";
    case "AUDIT_NOT_CONFIRMED":
      return "userConfirmedAudit 必须为 true（需用户在宿主 PrivacyAuditSheet 确认后方可外发）。";
    default:
      return `载荷未通过 FolioZero 隐私防火墙校验（${code}）：${details.join("; ")}`;
  }
}

async function handleCurateFolio(
  args: Record<string, unknown>,
  curator: FolioCurator,
) {
  const forbidden = containsForbiddenBinaryOrGps(args);
  if (forbidden) {
    const blocked = {
      ok: false,
      blocked: true,
      code: forbidden.code,
      blockedReason: describeBlockReason(forbidden.code, [forbidden.detail]),
      details: [forbidden.detail],
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  const fw = inspectPrivacyPayload(args);
  if (!fw.ok) {
    const blocked = {
      ok: false,
      blocked: true,
      code: fw.code,
      blockedReason: describeBlockReason(fw.code, fw.details),
      details: fw.details,
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  const plan = await curator.curate(fw.payload);
  const surfaceId = `surf_${fw.payload.tripId}`;
  const projected = projectEditorialSurface(surfaceId, fw.payload, plan);

  const a2uiMessages = [
    { createSurface: projected.createSurface },
    ...projected.dataUpdates.map((dm) => ({
      updateDataModel: {
        surfaceId: projected.surfaceId,
        path: dm.path,
        op: dm.op,
        value: dm.value,
      },
    })),
    {
      updateComponents: {
        surfaceId: projected.surfaceId,
        components: projected.components,
      },
    },
  ];

  const resultBody = {
    ok: true,
    emptyState: projected.emptyState,
    emptyReason: projected.emptyReason,
    coverAssetToken: projected.coverAssetToken,
    narrativeStyle: plan.narrativeStyle,
    privacyAudit: fw.audit,
    summary: plan.assistantChunks.join(""),
    reasoningChunks: plan.reasoningChunks,
    gradeStrategy: projected.gradeStrategy,
    surface: {
      namespace: A2UI_NAMESPACE,
      surfaceId: projected.surfaceId,
      createSurface: projected.createSurface,
      dataUpdates: projected.dataUpdates,
      components: projected.components,
      messages: a2uiMessages,
    },
  };

  return {
    isError: false,
    content: [{ type: "text", text: JSON.stringify(resultBody, null, 2) }],
    structuredContent: resultBody,
  };
}

async function handleCurateArtboard(
  args: Record<string, unknown>,
  curator: FolioCurator,
) {
  const forbidden = containsForbiddenBinaryOrGps(args);
  if (forbidden) {
    const blocked = {
      ok: false,
      blocked: true,
      code: forbidden.code,
      blockedReason: describeBlockReason(forbidden.code, [forbidden.detail]),
      details: [forbidden.detail],
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  const fw = inspectPrivacyPayload(args);
  if (!fw.ok) {
    const blocked = {
      ok: false,
      blocked: true,
      code: fw.code,
      blockedReason: describeBlockReason(fw.code, fw.details),
      details: fw.details,
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  const fallback = new DeterministicFakeCurator();
  const streamFn = curator.curateArtboardStream?.bind(curator) ?? fallback.curateArtboardStream.bind(fallback);
  const outcome = await streamFn(fw.payload, {});
  const surfaceId = `surf_${fw.payload.tripId}`;

  const lockedFrame = fw.payload.frames.find((f) => f.locked && !f.isCulled);
  const verified =
    !outcome.emptyState && outcome.rawDocument
      ? normalizeAndVerifyFreeformArtboard(
          outcome.rawDocument,
          fw.payload,
          lockedFrame
            ? {
                assetToken: lockedFrame.assetToken,
                record: {
                  locked: true,
                  role: "cover",
                  ...(lockedFrame.manualGrade ? { manualGrade: lockedFrame.manualGrade } : {}),
                },
              }
            : null,
        )
      : null;

  const resultBody = {
    ok: true,
    emptyState: outcome.emptyState || !verified,
    emptyReason: outcome.emptyReason,
    coverAssetToken: verified?.heroAssetToken ?? null,
    privacyAudit: fw.audit,
    summary: outcome.assistantChunks.join(""),
    reasoningChunks: outcome.reasoningChunks,
    artboard: verified
      ? {
          namespace: ARTBOARD_NAMESPACE,
          surfaceId,
          document: verified.document,
        }
      : null,
  };

  return {
    isError: false,
    content: [{ type: "text", text: JSON.stringify(resultBody, null, 2) }],
    structuredContent: resultBody,
  };
}

async function handleCurateArtboardDeck(
  args: Record<string, unknown>,
  curator: FolioCurator,
) {
  const forbidden = containsForbiddenBinaryOrGps(args);
  if (forbidden) {
    const blocked = {
      ok: false,
      blocked: true,
      code: forbidden.code,
      blockedReason: describeBlockReason(forbidden.code, [forbidden.detail]),
      details: [forbidden.detail],
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  const fw = inspectPrivacyPayload(args);
  if (!fw.ok) {
    const blocked = {
      ok: false,
      blocked: true,
      code: fw.code,
      blockedReason: describeBlockReason(fw.code, fw.details),
      details: fw.details,
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  const fallback = new DeterministicFakeCurator();
  const streamFn =
    curator.curateArtboardDeckStream?.bind(curator) ??
    fallback.curateArtboardDeckStream.bind(fallback);
  const outcome = await streamFn(fw.payload, {});
  const surfaceId = `surf_${fw.payload.tripId}`;

  const lockedFrame = fw.payload.frames.find((f) => f.locked && !f.isCulled);
  const verified =
    !outcome.emptyState && outcome.rawDeck
      ? normalizeAndVerifyFreeformArtboardDeck(
          outcome.rawDeck,
          fw.payload,
          lockedFrame
            ? {
                assetToken: lockedFrame.assetToken,
                record: {
                  locked: true,
                  role: "cover",
                  ...(lockedFrame.manualGrade ? { manualGrade: lockedFrame.manualGrade } : {}),
                },
              }
            : null,
        )
      : null;

  const resultBody = {
    ok: true,
    emptyState: outcome.emptyState || !verified,
    emptyReason: outcome.emptyReason,
    coverAssetToken: verified?.coverAssetToken ?? null,
    pageCount: verified?.pageCount ?? 0,
    privacyAudit: fw.audit,
    summary: outcome.assistantChunks.join(""),
    reasoningChunks: outcome.reasoningChunks,
    artboardDeck: verified
      ? {
          namespace: ARTBOARD_NAMESPACE,
          surfaceId,
          deck: verified.deck,
        }
      : null,
  };

  return {
    isError: false,
    content: [{ type: "text", text: JSON.stringify(resultBody, null, 2) }],
    structuredContent: resultBody,
  };
}

function handleInspectPrivacyPayload(args: Record<string, unknown>) {
  const target = "payload" in args ? args.payload : args;
  let serialized = "{}";
  try {
    serialized = JSON.stringify(target ?? {});
  } catch {
    serialized = "{}";
  }
  const payloadBytes = Buffer.byteLength(serialized, "utf8");
  const fw = inspectPrivacyPayload(target, payloadBytes);

  const report = fw.ok
    ? {
        ok: true,
        passed: true,
        rawImageBytes: fw.audit.rawImageBytes,
        payloadBytes,
        structuredPayloadBytes: fw.audit.structuredPayloadBytes,
        frameCount: fw.audit.frameCount,
        eligibleFrameCount: fw.audit.eligibleFrameCount,
        culledFrameCount: fw.audit.culledFrameCount,
        tripId: fw.payload.tripId,
        code: "PRIVACY_FIREWALL_PASSED",
        blockedReason: null,
        details: [],
      }
    : {
        ok: false,
        passed: false,
        rawImageBytes: 0,
        payloadBytes,
        structuredPayloadBytes: 0,
        frameCount: Array.isArray((target as Record<string, unknown>)?.frames)
          ? ((target as Record<string, unknown>).frames as unknown[]).length
          : 0,
        code: fw.code,
        blockedReason: describeBlockReason(fw.code, fw.details),
        details: fw.details,
      };

  return {
    isError: false,
    content: [{ type: "text", text: JSON.stringify(report, null, 2) }],
    structuredContent: report,
  };
}

export interface McpDeps {
  curator: FolioCurator;
}

export function registerMcpRoutes(app: Hono, deps: McpDeps) {
  app.get("/mcp", (c) => {
    c.header("Allow", "POST");
    c.header("X-FolioZero-Raw-Image-Bytes", "0");
    return c.json(
      {
        error: "Method Not Allowed",
        message: "Use HTTP POST with JSON-RPC 2.0 payloads for FolioZero MCP Streamable HTTP endpoint.",
      },
      405,
    );
  });

  app.post("/mcp", async (c) => {
    c.header("X-FolioZero-Raw-Image-Bytes", "0");

    let rawBody: unknown;
    try {
      rawBody = await c.req.json();
    } catch {
      return c.json(jsonRpcError(null, -32700, "Parse error: invalid JSON body"), 400);
    }

    if (!isPlainObject(rawBody)) {
      return c.json(jsonRpcError(null, -32600, "Invalid Request: expected JSON-RPC 2.0 object"), 400);
    }

    const req = rawBody as Partial<JsonRpcRequest>;
    const hasId = Object.prototype.hasOwnProperty.call(req, "id");
    const id = (hasId ? req.id : null) as string | number | null;

    if (req.jsonrpc !== "2.0" || typeof req.method !== "string" || req.method.length === 0) {
      return c.json(
        jsonRpcError(id, -32600, "Invalid Request: jsonrpc must be '2.0' and method must be a string"),
        400,
      );
    }

    if (!hasId || req.method.startsWith("notifications/")) {
      return c.body(null, 202);
    }

    const params = req.params === undefined ? {} : req.params;
    if (!isPlainObject(params)) {
      return c.json(jsonRpcError(id, -32602, "Invalid params: expected object"), 200);
    }

    switch (req.method) {
      case "initialize": {
        const requestedVersion =
          typeof params.protocolVersion === "string" ? params.protocolVersion : MCP_PROTOCOL_VERSION;
        const protocolVersion = SUPPORTED_PROTOCOL_VERSIONS.has(requestedVersion)
          ? requestedVersion
          : MCP_PROTOCOL_VERSION;

        return c.json(
          jsonRpcSuccess(id, {
            protocolVersion,
            capabilities: {
              tools: { listChanged: false },
            },
            serverInfo: {
              name: "foliozero-server",
              version: "0.2.0",
            },
            instructions:
              "FolioZero MCP tools enforce zero-raw-image privacy: never send raw pixels, base64 image URIs, raw GPS coordinates, or PII; use opaque asset://<tripId>/<frameId> tokens and user-confirmed on-device semantic summaries.",
          }),
          200,
        );
      }

      case "ping": {
        return c.json(jsonRpcSuccess(id, {}), 200);
      }

      case "tools/list": {
        return c.json(jsonRpcSuccess(id, { tools: MCP_TOOLS }), 200);
      }

      case "tools/call": {
        const toolName = params.name;
        if (typeof toolName !== "string" || toolName.length === 0) {
          return c.json(jsonRpcError(id, -32602, "Invalid params: tools/call requires a string 'name'"), 200);
        }

        const toolArgs = params.arguments === undefined ? {} : params.arguments;
        if (!isPlainObject(toolArgs)) {
          return c.json(jsonRpcError(id, -32602, "Invalid params: tools/call 'arguments' must be an object"), 200);
        }

        try {
          if (toolName === "curate_folio") {
            const result = await handleCurateFolio(toolArgs, deps.curator);
            return c.json(jsonRpcSuccess(id, result), 200);
          }
          if (toolName === "curate_artboard") {
            const result = await handleCurateArtboard(toolArgs, deps.curator);
            return c.json(jsonRpcSuccess(id, result), 200);
          }
          if (toolName === "curate_artboard_deck") {
            const result = await handleCurateArtboardDeck(toolArgs, deps.curator);
            return c.json(jsonRpcSuccess(id, result), 200);
          }
          if (toolName === "inspect_privacy_payload") {
            const result = handleInspectPrivacyPayload(toolArgs);
            return c.json(jsonRpcSuccess(id, result), 200);
          }
          return c.json(jsonRpcError(id, -32602, `Unknown tool: ${toolName}`), 200);
        } catch (err) {
          const message = err instanceof Error ? err.message : "Internal tool execution error";
          return c.json(jsonRpcError(id, -32603, message), 200);
        }
      }

      default:
        return c.json(jsonRpcError(id, -32601, `Method not found: ${req.method}`), 200);
    }
  });
}
