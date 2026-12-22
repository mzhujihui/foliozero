import type { Hono } from "hono";
import { rankItems } from "../../../scripts/checks/scoring-engine.mjs";
import { inspectPrivacyPayload } from "./privacy-firewall.js";
import type { PlanAnalyzer } from "./provider.js";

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

const FORBIDDEN_BINARY_PATTERNS = [
  /data:image\//i,
  /;base64,/i,
  /^\/9j\//,
  /^iVBORw0KGgo/,
];

const MCP_TOOLS = [
  {
    name: "compare_options",
    title: "Compare Structured Options (Zero-Raw-Image)",
    description:
      "Evaluate and rank structured options using RollMorph's zero-raw-image privacy firewall and deterministic weighted_sum scoring engine. Rejects raw images, base64 payloads, unconfirmed redactions, and non-opaque asset tokens.",
    inputSchema: {
      type: "object",
      required: ["batchId", "modeHint", "userConfirmedRedaction", "items"],
      properties: {
        batchId: {
          type: "string",
          pattern: "^[a-z0-9_-]{3,40}$",
          description: "Opaque batch identifier.",
        },
        modeHint: {
          type: "string",
          enum: ["auto", "compare_screenshots", "cull_burst_photos"],
        },
        userConfirmedRedaction: {
          type: "boolean",
          const: true,
          description: "Must be true after explicit user confirmation on device.",
        },
        userGoal: {
          type: "string",
          maxLength: 160,
        },
        items: {
          type: "array",
          minItems: 2,
          maxItems: 40,
          items: {
            type: "object",
            required: ["assetToken", "label", "attributes"],
            properties: {
              assetToken: {
                type: "string",
                pattern: "^asset://[a-z0-9_-]+/[a-z0-9_-]+$",
              },
              label: { type: "string", minLength: 1, maxLength: 64 },
              attributes: {
                type: "object",
                minProperties: 1,
                maxProperties: 16,
              },
              riskNotes: {
                type: "array",
                maxItems: 5,
                items: { type: "string", maxLength: 64 },
              },
            },
            additionalProperties: false,
          },
        },
        weightsOverride: {
          type: "object",
          description: "Optional dimension weight overrides (0..1 per numeric dimension key).",
          additionalProperties: { type: "number", minimum: 0, maximum: 1 },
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
      "Audit any candidate outbound payload against RollMorph's zero-raw-image privacy firewall. Returns byte statistics, validation verdict, and exact block code/reason without uploading or storing image pixels.",
    inputSchema: {
      type: "object",
      required: ["payload"],
      properties: {
        payload: {
          type: "object",
          description: "Arbitrary outbound payload to audit against RollMorph's privacy contract.",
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
    case "UNKNOWN_OR_FORBIDDEN_KEY":
      return `载荷包含未在协议白名单中声明的字段（疑似未脱敏文本或原始图像字段）：${details.join("; ")}`;
    case "INVALID_ASSET_TOKEN":
      return "assetToken 必须为不透明引用格式 asset://<batch>/<item>，禁止泄露本地文件路径或真实资产标识。";
    case "REDACTION_NOT_CONFIRMED":
      return "userConfirmedRedaction 必须为 true（需用户在端侧隐私核验滑块确认后方可外发）。";
    default:
      return `载荷未通过 RollMorph 隐私防火墙校验（${code}）：${details.join("; ")}`;
  }
}

function itemIdFromToken(token: string, index: number): string {
  const tail = token.split("/").pop();
  return tail && tail.length > 0 ? tail : `item_${index + 1}`;
}

function containsForbiddenBinary(value: unknown): boolean {
  let serialized = "";
  try {
    serialized = JSON.stringify(value ?? {});
  } catch {
    return false;
  }
  return FORBIDDEN_BINARY_PATTERNS.some((re) => re.test(serialized));
}

async function handleCompareOptions(
  args: Record<string, unknown>,
  analyzer: PlanAnalyzer,
) {
  if (containsForbiddenBinary(args)) {
    const blocked = {
      ok: false,
      blocked: true,
      code: "FORBIDDEN_IMAGE_OR_RAW_CONTENT",
      blockedReason: describeBlockReason("FORBIDDEN_IMAGE_OR_RAW_CONTENT", []),
      details: ["Detected forbidden image/base64 data URI in tool arguments."],
      rawImageBytes: 0,
    };
    return {
      isError: true,
      content: [{ type: "text", text: JSON.stringify(blocked, null, 2) }],
      structuredContent: blocked,
    };
  }

  let weightsOverride: Record<string, number> | null = null;
  const payloadCandidate: Record<string, unknown> = { ...args };

  if ("weightsOverride" in payloadCandidate) {
    const rawWeights = payloadCandidate.weightsOverride;
    delete payloadCandidate.weightsOverride;

    if (rawWeights !== undefined && rawWeights !== null) {
      if (!isPlainObject(rawWeights)) {
        const errBody = {
          ok: false,
          code: "INVALID_WEIGHTS_OVERRIDE",
          details: ["weightsOverride must be an object mapping dimension keys to numbers in [0, 1]."],
          rawImageBytes: 0,
        };
        return {
          isError: true,
          content: [{ type: "text", text: JSON.stringify(errBody, null, 2) }],
          structuredContent: errBody,
        };
      }
      const validated: Record<string, number> = {};
      for (const [k, v] of Object.entries(rawWeights)) {
        if (typeof v !== "number" || !Number.isFinite(v) || v < 0 || v > 1) {
          const errBody = {
            ok: false,
            code: "INVALID_WEIGHTS_OVERRIDE",
            details: [`weightsOverride.${k} must be a finite number between 0 and 1.`],
            rawImageBytes: 0,
          };
          return {
            isError: true,
            content: [{ type: "text", text: JSON.stringify(errBody, null, 2) }],
            structuredContent: errBody,
          };
        }
        validated[k] = v;
      }
      weightsOverride = validated;
    }
  }

  const fw = inspectPrivacyPayload(payloadCandidate);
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

  const plan = await analyzer.analyze(fw.payload);
  const scoring = {
    formula: "weighted_sum" as const,
    normalization: "min_max" as const,
    dimensions: plan.dimensions,
    hardFilters: plan.hardFilters,
  };

  const appliedWeights: Record<string, number> = {};
  for (const dim of plan.dimensions) {
    appliedWeights[dim.key] =
      weightsOverride && Object.prototype.hasOwnProperty.call(weightsOverride, dim.key)
        ? weightsOverride[dim.key]
        : dim.defaultWeight;
  }

  const normalizedItems = fw.payload.items.map((item, idx) => ({
    id: itemIdFromToken(item.assetToken, idx),
    assetToken: item.assetToken,
    label: item.label,
    eliminated: false,
    attributes: item.attributes,
    riskNotes: item.riskNotes ?? [],
  }));

  const ranked = rankItems(normalizedItems, scoring, appliedWeights);
  const itemById = new Map(normalizedItems.map((it) => [it.id, it]));

  const ranking = ranked.map((entry, idx) => {
    const source = itemById.get(entry.id)!;
    return {
      rank: idx + 1,
      id: entry.id,
      assetToken: source.assetToken,
      label: entry.label,
      score: entry.score,
      eliminated: entry.eliminated,
      filteredOut: entry.filteredOut,
      riskNotes: source.riskNotes,
      attributes: source.attributes,
    };
  });

  const riskSummary = normalizedItems
    .filter((it) => it.riskNotes.length > 0)
    .map((it) => ({
      id: it.id,
      label: it.label,
      riskNotes: it.riskNotes,
    }));

  const topChoice = ranking[0] ?? null;

  const resultBody = {
    ok: true,
    mode: plan.resolvedMode,
    privacyAudit: fw.audit,
    topChoice: topChoice
      ? { id: topChoice.id, label: topChoice.label, score: topChoice.score }
      : null,
    summary: plan.assistantSummary,
    reasoningSummary: plan.reasoningSummary,
    riskBadge: {
      label: plan.riskBadgeLabel ?? "端侧实时对比就绪",
      severity: plan.riskSeverity ?? "info",
    },
    riskSummary,
    scoring,
    appliedWeights,
    ranking,
    suggestedEliminateIds: plan.suggestedEliminateIds,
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
        itemCount: fw.audit.itemCount,
        batchId: fw.payload.batchId,
        modeHint: fw.payload.modeHint,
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
        itemCount: Array.isArray((target as Record<string, unknown>)?.items)
          ? ((target as Record<string, unknown>).items as unknown[]).length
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
  analyzer: PlanAnalyzer;
}

export function registerMcpRoutes(app: Hono, deps: McpDeps) {
  app.get("/mcp", (c) => {
    c.header("Allow", "POST");
    c.header("X-RollMorph-Raw-Image-Bytes", "0");
    return c.json(
      {
        error: "Method Not Allowed",
        message: "Use HTTP POST with JSON-RPC 2.0 payloads for RollMorph MCP Streamable HTTP endpoint.",
      },
      405,
    );
  });

  app.post("/mcp", async (c) => {
    c.header("X-RollMorph-Raw-Image-Bytes", "0");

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
      return c.json(jsonRpcError(id, -32600, "Invalid Request: jsonrpc must be '2.0' and method must be a string"), 400);
    }

    // Standard MCP Streamable HTTP notification handling (e.g. notifications/initialized)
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
              name: "rollmorph-server",
              version: "0.1.0",
            },
            instructions:
              "RollMorph MCP tools enforce zero-raw-image privacy: never send raw image bytes, base64 image URIs, or unredacted OCR text; use opaque asset://<batch>/<item> tokens and user-confirmed structured attributes.",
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
          if (toolName === "compare_options") {
            const result = await handleCompareOptions(toolArgs, deps.analyzer);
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
