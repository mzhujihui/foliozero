import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Hono } from "hono";
import { streamSSE } from "hono/streaming";
import { registerMcpRoutes } from "./mcp.js";
import { inspectPrivacyPayload } from "./privacy-firewall.js";
import { projectSurface } from "./projector.js";
import { RunStore, UserActionRequestSchema } from "./protocol.js";
import { createAnalyzerFromEnv, type PlanAnalyzer } from "./provider.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../../..");

export interface ServerDeps {
  analyzer?: PlanAnalyzer;
  store?: RunStore;
}

export function createApp(deps: ServerDeps = {}) {
  const app = new Hono();
  const store = deps.store ?? new RunStore();
  const analyzer = deps.analyzer ?? createAnalyzerFromEnv();
  const catalogSpec = JSON.parse(
    fs.readFileSync(path.join(REPO_ROOT, "spec/a2ui-catalog.v1.json"), "utf8"),
  );

  app.get("/health", (c) => {
    return c.json({ ok: true, service: "rollmorph-server", rawImageUploadAllowed: false });
  });

  app.get("/v1/catalog", (c) => {
    return c.json(catalogSpec);
  });

  /**
   * Downstream SSE endpoint carrying official AG-UI events + A2UI 1.0 CUSTOM envelopes.
   * Upstream interactions go exclusively via POST /v1/runs/:runId/actions.
   */
  app.post("/v1/runs/stream", async (c) => {
    const rawText = await c.req.text();
    let parsedJson: unknown;
    try {
      parsedJson = JSON.parse(rawText);
    } catch {
      return c.json({ ok: false, code: "INVALID_JSON_BODY" }, 400);
    }

    const fw = inspectPrivacyPayload(parsedJson, Buffer.byteLength(rawText, "utf8"));
    if (!fw.ok) {
      return c.json({ ok: false, code: fw.code, details: fw.details }, 400);
    }

    const runId = `run_${crypto.randomBytes(6).toString("hex")}`;
    const threadId = `thread_${fw.payload.batchId}`;
    const surfaceId = `surf_${fw.payload.batchId}`;
    const rec = store.create(runId, threadId, surfaceId, fw.audit);

    c.header("X-RollMorph-Run-Id", runId);
    c.header("X-RollMorph-Raw-Image-Bytes", "0");
    c.header("X-RollMorph-Payload-Bytes", String(fw.audit.structuredPayloadBytes));

    return streamSSE(c, async (stream) => {
      const emit = async (
        partial: Parameters<RunStore["appendEvent"]>[1],
      ) => {
        const ev = store.appendEvent(rec, partial);
        await stream.writeSSE({
          id: String(ev.seq),
          event: ev.type,
          data: JSON.stringify(ev),
        });
      };

      const abortController = new AbortController();
      c.req.raw.signal.addEventListener("abort", () => {
        abortController.abort();
      });

      try {
        await emit({ type: "RUN_STARTED" });

        const plan = await analyzer.analyze(fw.payload, abortController.signal);
        if (rec.stopRequested) {
          rec.status = "stopped";
          await emit({ type: "RUN_FINISHED" });
          return;
        }

        await emit({
          type: "CUSTOM",
          name: "rollmorph.reasoning.v1",
          value: { delta: plan.reasoningSummary },
        });

        const messageId = `msg_${runId}`;
        await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
        await emit({ type: "TEXT_MESSAGE_CONTENT", messageId, delta: plan.assistantSummary });
        await emit({ type: "TEXT_MESSAGE_END", messageId });

        if (rec.stopRequested) {
          rec.status = "stopped";
          await emit({ type: "RUN_FINISHED" });
          return;
        }

        const projected = projectSurface(surfaceId, fw.payload, plan);
        for (const dm of projected.dataUpdates) {
          await emit({
            type: "CUSTOM",
            name: "rollmorph.a2ui.v1",
            value: {
              dataModelUpdate: {
                surfaceId: projected.surfaceId,
                path: dm.path,
                value: dm.value,
              },
            },
          });
        }

        await emit({
          type: "CUSTOM",
          name: "rollmorph.a2ui.v1",
          value: {
            surfaceUpdate: {
              surfaceId: projected.surfaceId,
              components: projected.components,
            },
          },
        });

        await emit({
          type: "CUSTOM",
          name: "rollmorph.a2ui.v1",
          value: {
            beginRendering: projected.beginRendering,
          },
        });

        rec.status = "finished";
        await emit({ type: "RUN_FINISHED" });
      } catch (err) {
        rec.status = "error";
        const msg = err instanceof Error ? err.message : "UNKNOWN_SERVER_ERROR";
        await emit({ type: "RUN_ERROR", code: "RUN_EXECUTION_FAILED", message: msg });
      }
    });
  });

  /**
   * Upstream HTTP POST for discrete user actions (never full sendDataModel round-trips).
   */
  app.post("/v1/runs/:runId/actions", async (c) => {
    const runId = c.req.param("runId");
    const rec = store.get(runId);
    if (!rec) {
      return c.json({ ok: false, code: "RUN_NOT_FOUND" }, 404);
    }

    let rawBody: unknown;
    try {
      rawBody = await c.req.json();
    } catch {
      return c.json({ ok: false, code: "INVALID_JSON_BODY" }, 400);
    }

    // Explicitly forbid full sendDataModel round-trips
    if (
      rawBody &&
      typeof rawBody === "object" &&
      ("dataModel" in rawBody || "sendDataModel" in rawBody)
    ) {
      return c.json({ ok: false, code: "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN" }, 400);
    }

    const parsed = UserActionRequestSchema.safeParse(rawBody);
    if (!parsed.success) {
      return c.json(
        {
          ok: false,
          code: "INVALID_USER_ACTION",
          details: parsed.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`),
        },
        400,
      );
    }

    const action = parsed.data;
    if (action.actionId === "stop_run") {
      // Server-side stop adjudication: finished runs stay finished; running runs become stopped.
      if (rec.status === "running") {
        rec.stopRequested = true;
        rec.status = "stopped";
      }
      return c.json({ ok: true, runId, status: rec.status });
    }

    if (action.actionId === "eliminate_item" || action.actionId === "restore_item") {
      const itemId = typeof action.payload.itemId === "string" ? action.payload.itemId : "";
      if (!itemId) {
        return c.json({ ok: false, code: "MISSING_ITEM_ID" }, 400);
      }
      if (action.actionId === "eliminate_item") rec.eliminatedIds.add(itemId);
      else rec.eliminatedIds.delete(itemId);

      const ev = store.appendEvent(rec, {
        type: "CUSTOM",
        name: "rollmorph.a2ui.v1",
        value: {
          dataModelUpdate: {
            surfaceId: rec.surfaceId,
            path: "/selection",
            value: { eliminatedIds: Array.from(rec.eliminatedIds) },
          },
        },
      });
      return c.json({
        ok: true,
        runId,
        eliminatedIds: Array.from(rec.eliminatedIds),
        event: ev,
      });
    }

    return c.json({ ok: true, runId, acceptedAction: action.actionId, status: rec.status });
  });

  /**
   * Export recorded AG-UI / A2UI JSONL replay for offline demos & Inspector timeline.
   */
  app.get("/v1/runs/:runId/replay.jsonl", (c) => {
    const runId = c.req.param("runId");
    const jsonl = store.exportReplayJsonl(runId);
    if (!jsonl) {
      return c.json({ ok: false, code: "RUN_NOT_FOUND" }, 404);
    }
    return c.text(jsonl, 200, { "Content-Type": "application/x-ndjson; charset=utf-8" });
  });

  /**
   * Standard MCP Streamable HTTP JSON-RPC 2.0 endpoint (/mcp).
   */
  registerMcpRoutes(app, { analyzer });

  return { app, store };
}
