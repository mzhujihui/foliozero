import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Hono } from "hono";
import { streamSSE } from "hono/streaming";
import {
  applyGradePlanWithUndo,
  clampGrade,
  computeGroupGradePlan,
  undoGradePlan,
} from "../../../scripts/checks/grading-engine.mjs";
import {
  computeArtboardDeckRFC6902Patches,
  computeArtboardRFC6902Patches,
  normalizeAndVerifyFreeformArtboard,
  normalizeAndVerifyFreeformArtboardDeck,
} from "./artboard-schema.js";
import {
  A2UI_NAMESPACE,
  ARTBOARD_DECK_SCHEMA_ID,
  ARTBOARD_NAMESPACE,
  ARTBOARD_SCHEMA_ID,
  CATALOG_ID,
  REASONING_NAMESPACE,
} from "./catalog.js";
import { registerMcpRoutes } from "./mcp.js";
import { inspectPrivacyPayload, ManualGradeSchema } from "./privacy-firewall.js";
import { projectEditorialSurface, projectRelayoutPatch } from "./projector.js";
import { RunStore, UserActionRequestSchema, type AgUiEvent } from "./protocol.js";
import {
  createCuratorFromEnv,
  DeterministicFakeCurator,
  OpenAICompatibleCurator,
  type FolioCurator,
} from "./provider.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../../..");

export interface ServerDeps {
  curator?: FolioCurator;
  store?: RunStore;
}

function serializeLockedAssets(rec: ReturnType<RunStore["create"]>) {
  const lockedObj: Record<string, unknown> = {};
  for (const [token, info] of rec.lockedAssets.entries()) {
    lockedObj[token] = info;
  }
  return lockedObj;
}

export function createApp(deps: ServerDeps = {}) {
  const app = new Hono();
  const store = deps.store ?? new RunStore();
  const curator = deps.curator ?? createCuratorFromEnv();
  const fallbackArtboardCurator = new DeterministicFakeCurator();
  const catalogSpec = JSON.parse(
    fs.readFileSync(path.join(REPO_ROOT, "spec/a2ui-catalog.v1.json"), "utf8"),
  );
  const artboardSpec = JSON.parse(
    fs.readFileSync(path.join(REPO_ROOT, "spec/artboard.v1.schema.json"), "utf8"),
  );

  app.use("*", async (c, next) => {
    const startedAt = Date.now();
    await next();
    if (process.env.NODE_ENV !== "test") {
      console.log(
        `[foliozero-server] ${c.req.method} ${c.req.path} -> ${c.res.status} (${Date.now() - startedAt}ms)`,
      );
    }
  });

  app.get("/health", (c) => {
    const isRealLLM = curator instanceof OpenAICompatibleCurator;
    const llmMode = isRealLLM
      ? "openai-compatible"
      : curator instanceof DeterministicFakeCurator
        ? "fake"
        : "custom";
    const llmModel = isRealLLM
      ? (process.env.LLM_MODEL?.trim() || "openai-compatible")
      : llmMode === "fake"
        ? "deterministic-fake"
        : "custom";
    const llmReasoningEffort = isRealLLM
      ? (process.env.LLM_REASONING_EFFORT?.trim() || "low")
      : "none";
    return c.json({
      ok: true,
      service: "foliozero-server",
      llmMode,
      llmModel,
      llmReasoningEffort,
      protocol: {
        agUi: "1.0",
        a2ui: "1.0",
        catalogId: CATALOG_ID,
        artboardSchemaId: ARTBOARD_SCHEMA_ID,
        artboardDeckSchemaId: ARTBOARD_DECK_SCHEMA_ID,
      },
      rawImageUploadAllowed: false,
    });
  });

  app.get("/v1/catalog", (c) => {
    return c.json(catalogSpec);
  });

  app.get("/v1/artboard-schema", (c) => {
    return c.json(artboardSpec);
  });

  /**
   * Downstream SSE endpoint carrying official AG-UI 1.0 events + A2UI v1.0 CUSTOM envelopes.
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
    const threadId = `thread_${fw.payload.tripId}`;
    const surfaceId = `surf_${fw.payload.tripId}`;
    const rec = store.create(runId, threadId, surfaceId, fw.audit, fw.payload);

    c.header("X-FolioZero-Run-Id", runId);
    c.header("X-FolioZero-Raw-Image-Bytes", "0");
    c.header("X-FolioZero-Payload-Bytes", String(fw.audit.structuredPayloadBytes));

    return streamSSE(c, async (stream) => {
      const emit = async (partial: Parameters<RunStore["appendEvent"]>[1]) => {
        const ev = store.appendEvent(rec, partial);
        await stream.writeSSE({
          id: String(ev.seq),
          event: ev.type,
          data: JSON.stringify(ev),
        });
      };

      const onClientAbort = () => {
        if (!rec.abortController.signal.aborted) {
          rec.abortController.abort(new Error("CLIENT_DISCONNECTED"));
        }
      };
      c.req.raw.signal.addEventListener("abort", onClientAbort, { once: true });

      const isStopped = () => rec.stopRequested || rec.abortController.signal.aborted;
      const finishIfStopped = async (): Promise<boolean> => {
        if (!isStopped()) {
          return false;
        }
        rec.status = "stopped";
        await emit({ type: "RUN_FINISHED" });
        return true;
      };

      try {
        await emit({ type: "RUN_STARTED" });

        const messageId = `msg_${runId}`;
        let textStreamOpened = false;
        const bufferedAssistantChunks: string[] = [];

        const plan = curator.curateStream
          ? await curator.curateStream(
              fw.payload,
              {
                onReasoningChunk: async (chunk) => {
                  if (isStopped()) return;
                  if (!textStreamOpened) {
                    await emit({
                      type: "CUSTOM",
                      name: REASONING_NAMESPACE,
                      value: { delta: chunk },
                    });
                  }
                },
                onAssistantChunk: async (chunk) => {
                  if (isStopped()) return;
                  if (!textStreamOpened) {
                    textStreamOpened = true;
                    await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
                  }
                  await emit({
                    type: "TEXT_MESSAGE_CONTENT",
                    messageId,
                    delta: chunk,
                  });
                },
              },
              rec.abortController.signal,
            )
          : await curator.curate(fw.payload, rec.abortController.signal);

        if (await finishIfStopped()) return;

        if (!curator.curateStream) {
          for (const chunk of plan.reasoningChunks) {
            if (await finishIfStopped()) return;
            await emit({
              type: "CUSTOM",
              name: REASONING_NAMESPACE,
              value: { delta: chunk },
            });
          }
          bufferedAssistantChunks.push(...plan.assistantChunks);
        }

        if (!textStreamOpened) {
          await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
          textStreamOpened = true;
          for (const chunk of bufferedAssistantChunks) {
            if (await finishIfStopped()) return;
            await emit({
              type: "TEXT_MESSAGE_CONTENT",
              messageId,
              delta: chunk,
            });
          }
        }
        await emit({ type: "TEXT_MESSAGE_END", messageId });
        if (await finishIfStopped()) return;

        const projected = projectEditorialSurface(surfaceId, rec.payload, plan);
        rec.coverAssetToken = projected.coverAssetToken;
        rec.narrativeStyle = plan.narrativeStyle;

        await emit({
          type: "STATE_SNAPSHOT",
          snapshot: {
            tripId: rec.payload.tripId,
            surfaceId,
            status: "projecting",
            narrativeStyle: rec.narrativeStyle,
            emptyState: projected.emptyState,
            eligibleCount: fw.audit.eligibleFrameCount,
            culledCount: fw.audit.culledFrameCount,
            coverAssetToken: projected.coverAssetToken,
            lockedAssets: serializeLockedAssets(rec),
          },
        });

        await emit({
          type: "CUSTOM",
          name: A2UI_NAMESPACE,
          value: { createSurface: projected.createSurface },
        });

        for (const dm of projected.dataUpdates) {
          if (await finishIfStopped()) return;
          await emit({
            type: "CUSTOM",
            name: A2UI_NAMESPACE,
            value: {
              updateDataModel: {
                surfaceId: projected.surfaceId,
                path: dm.path,
                op: dm.op,
                value: dm.value,
              },
            },
          });
        }

        await emit({
          type: "CUSTOM",
          name: A2UI_NAMESPACE,
          value: {
            updateComponents: {
              surfaceId: projected.surfaceId,
              components: projected.components,
            },
          },
        });

        await emit({
          type: "STATE_DELTA",
          delta: [{ op: "replace", path: "/status", value: projected.emptyState ? "empty" : "ready" }],
        });

        rec.status = "finished";
        await emit({ type: "RUN_FINISHED" });
      } catch (err) {
        if (isStopped()) {
          rec.status = "stopped";
          await emit({ type: "RUN_FINISHED" });
          return;
        }
        rec.status = "error";
        const msg = err instanceof Error ? err.message : "UNKNOWN_SERVER_ERROR";
        await emit({ type: "RUN_ERROR", code: "RUN_EXECUTION_FAILED", message: msg });
      } finally {
        c.req.raw.signal.removeEventListener("abort", onClientAbort);
      }
    });
  });

  /**
   * Downstream SSE endpoint carrying official AG-UI 1.0 events + `foliozero.artboard.v1` (`updateArtboard`).
   */
  app.post("/v1/artboards/stream", async (c) => {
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
    const threadId = `thread_${fw.payload.tripId}`;
    const surfaceId = `surf_${fw.payload.tripId}`;
    const rec = store.create(runId, threadId, surfaceId, fw.audit, fw.payload);

    c.header("X-FolioZero-Run-Id", runId);
    c.header("X-FolioZero-Raw-Image-Bytes", "0");
    c.header("X-FolioZero-Payload-Bytes", String(fw.audit.structuredPayloadBytes));

    return streamSSE(c, async (stream) => {
      const emit = async (partial: Parameters<RunStore["appendEvent"]>[1]) => {
        const ev = store.appendEvent(rec, partial);
        await stream.writeSSE({
          id: String(ev.seq),
          event: ev.type,
          data: JSON.stringify(ev),
        });
      };

      const onClientAbort = () => {
        if (!rec.abortController.signal.aborted) {
          rec.abortController.abort(new Error("CLIENT_DISCONNECTED"));
        }
      };
      c.req.raw.signal.addEventListener("abort", onClientAbort, { once: true });

      const isStopped = () => rec.stopRequested || rec.abortController.signal.aborted;
      const finishIfStopped = async (): Promise<boolean> => {
        if (!isStopped()) return false;
        rec.status = "stopped";
        await emit({ type: "RUN_FINISHED" });
        return true;
      };

      try {
        await emit({ type: "RUN_STARTED" });

        const messageId = `msg_${runId}`;
        let textStreamOpened = false;

        const artboardStreamFn =
          curator.curateArtboardStream?.bind(curator) ??
          fallbackArtboardCurator.curateArtboardStream.bind(fallbackArtboardCurator);

        const outcome = await artboardStreamFn(
          fw.payload,
          {
            onReasoningChunk: async (chunk) => {
              if (isStopped() || textStreamOpened) return;
              await emit({
                type: "CUSTOM",
                name: REASONING_NAMESPACE,
                value: { delta: chunk },
              });
            },
            onAssistantChunk: async (chunk) => {
              if (isStopped()) return;
              if (!textStreamOpened) {
                textStreamOpened = true;
                await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
              }
              await emit({
                type: "TEXT_MESSAGE_CONTENT",
                messageId,
                delta: chunk,
              });
            },
          },
          rec.abortController.signal,
        );

        if (await finishIfStopped()) return;

        if (!textStreamOpened) {
          await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
        }
        await emit({ type: "TEXT_MESSAGE_END", messageId });
        if (await finishIfStopped()) return;

        const firstLockedEntry = [...rec.lockedAssets.entries()].find(
          ([, info]) => info.role === "cover",
        );

        let verifiedDoc: Record<string, unknown> | null = null;
        let heroAssetToken: string | null = null;
        let layoutConcept = "empty";
        let paletteConcept = "empty";

        if (!outcome.emptyState && outcome.rawDocument) {
          const verified = normalizeAndVerifyFreeformArtboard(
            outcome.rawDocument,
            rec.payload,
            firstLockedEntry
              ? { assetToken: firstLockedEntry[0], record: firstLockedEntry[1] }
              : null,
          );
          verifiedDoc = verified.document;
          heroAssetToken = verified.heroAssetToken;
          const axes = (verifiedDoc.direction as Record<string, any> | undefined)?.axes;
          layoutConcept = String(axes?.layout ?? "freeform");
          paletteConcept = String(axes?.palette ?? "custom");
        }

        rec.coverAssetToken = heroAssetToken;
        rec.artboardLayoutConcept = layoutConcept;
        rec.artboardPaletteConcept = paletteConcept;
        rec.artboardDocument = verifiedDoc;

        await emit({
          type: "STATE_SNAPSHOT",
          snapshot: {
            tripId: rec.payload.tripId,
            surfaceId,
            status: "projecting",
            artboardLayoutConcept: layoutConcept,
            artboardPaletteConcept: paletteConcept,
            emptyState: outcome.emptyState || !verifiedDoc,
            eligibleCount: fw.audit.eligibleFrameCount,
            culledCount: fw.audit.culledFrameCount,
            coverAssetToken: heroAssetToken,
            lockedAssets: serializeLockedAssets(rec),
          },
        });

        if (verifiedDoc) {
          await emit({
            type: "CUSTOM",
            name: ARTBOARD_NAMESPACE,
            value: {
              updateArtboard: {
                surfaceId,
                document: verifiedDoc,
              },
            },
          });
        }

        await emit({
          type: "STATE_DELTA",
          delta: [
            {
              op: "replace",
              path: "/status",
              value: outcome.emptyState || !verifiedDoc ? "empty" : "ready",
            },
          ],
        });

        rec.status = "finished";
        await emit({ type: "RUN_FINISHED" });
      } catch (err) {
        if (isStopped()) {
          rec.status = "stopped";
          await emit({ type: "RUN_FINISHED" });
          return;
        }
        rec.status = "error";
        const msg = err instanceof Error ? err.message : "UNKNOWN_SERVER_ERROR";
        await emit({ type: "RUN_ERROR", code: "RUN_EXECUTION_FAILED", message: msg });
      } finally {
        c.req.raw.signal.removeEventListener("abort", onClientAbort);
      }
    });
  });

  /**
   * Downstream SSE endpoint carrying official AG-UI 1.0 events + `foliozero.artboard.v1` (`updateArtboardDeck`).
   * Unrestricted Zero-Raw-Image Multi-Page Zine Director (Tab 2 小红书 3:4 多页刊).
   */
  app.post("/v1/artboard-decks/stream", async (c) => {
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
    const threadId = `thread_${fw.payload.tripId}`;
    const surfaceId = `surf_${fw.payload.tripId}`;
    const rec = store.create(runId, threadId, surfaceId, fw.audit, fw.payload);

    c.header("X-FolioZero-Run-Id", runId);
    c.header("X-FolioZero-Raw-Image-Bytes", "0");
    c.header("X-FolioZero-Payload-Bytes", String(fw.audit.structuredPayloadBytes));

    return streamSSE(c, async (stream) => {
      const emit = async (partial: Parameters<RunStore["appendEvent"]>[1]) => {
        const ev = store.appendEvent(rec, partial);
        await stream.writeSSE({
          id: String(ev.seq),
          event: ev.type,
          data: JSON.stringify(ev),
        });
      };

      const onClientAbort = () => {
        if (!rec.abortController.signal.aborted) {
          rec.abortController.abort(new Error("CLIENT_DISCONNECTED"));
        }
      };
      c.req.raw.signal.addEventListener("abort", onClientAbort, { once: true });

      const isStopped = () => rec.stopRequested || rec.abortController.signal.aborted;
      const finishIfStopped = async (): Promise<boolean> => {
        if (!isStopped()) return false;
        rec.status = "stopped";
        await emit({ type: "RUN_FINISHED" });
        return true;
      };

      try {
        await emit({ type: "RUN_STARTED" });

        const messageId = `msg_${runId}`;
        let textStreamOpened = false;

        const deckStreamFn =
          curator.curateArtboardDeckStream?.bind(curator) ??
          fallbackArtboardCurator.curateArtboardDeckStream.bind(fallbackArtboardCurator);

        const outcome = await deckStreamFn(
          fw.payload,
          {
            onReasoningChunk: async (chunk) => {
              if (isStopped() || textStreamOpened) return;
              await emit({
                type: "CUSTOM",
                name: REASONING_NAMESPACE,
                value: { delta: chunk },
              });
            },
            onAssistantChunk: async (chunk) => {
              if (isStopped()) return;
              if (!textStreamOpened) {
                textStreamOpened = true;
                await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
              }
              await emit({
                type: "TEXT_MESSAGE_CONTENT",
                messageId,
                delta: chunk,
              });
            },
          },
          rec.abortController.signal,
        );

        if (await finishIfStopped()) return;

        if (!textStreamOpened) {
          await emit({ type: "TEXT_MESSAGE_START", messageId, role: "assistant" });
        }
        await emit({ type: "TEXT_MESSAGE_END", messageId });
        if (await finishIfStopped()) return;

        const firstLockedEntry = [...rec.lockedAssets.entries()].find(
          ([, info]) => info.role === "cover",
        );

        let verifiedDeck: Record<string, unknown> | null = null;
        let coverAssetToken: string | null = null;
        let pageCount = 0;
        let deckConcept = "empty";

        if (!outcome.emptyState && outcome.rawDeck) {
          const verified = normalizeAndVerifyFreeformArtboardDeck(
            outcome.rawDeck,
            rec.payload,
            firstLockedEntry
              ? { assetToken: firstLockedEntry[0], record: firstLockedEntry[1] }
              : null,
          );
          verifiedDeck = verified.deck;
          coverAssetToken = verified.coverAssetToken;
          pageCount = verified.pageCount;
          deckConcept = String(verifiedDeck.concept ?? "freeform-deck");
        }

        rec.coverAssetToken = coverAssetToken;
        rec.artboardDeckConcept = deckConcept;
        rec.artboardDeck = verifiedDeck;

        await emit({
          type: "STATE_SNAPSHOT",
          snapshot: {
            tripId: rec.payload.tripId,
            surfaceId,
            status: "projecting",
            artboardDeckConcept: deckConcept,
            artboardDeckPageCount: pageCount,
            emptyState: outcome.emptyState || !verifiedDeck,
            eligibleCount: fw.audit.eligibleFrameCount,
            culledCount: fw.audit.culledFrameCount,
            coverAssetToken,
            lockedAssets: serializeLockedAssets(rec),
          },
        });

        if (verifiedDeck) {
          await emit({
            type: "CUSTOM",
            name: ARTBOARD_NAMESPACE,
            value: {
              updateArtboardDeck: {
                surfaceId,
                deck: verifiedDeck,
              },
            },
          });
        }

        await emit({
          type: "STATE_DELTA",
          delta: [
            {
              op: "replace",
              path: "/status",
              value: outcome.emptyState || !verifiedDeck ? "empty" : "ready",
            },
          ],
        });

        rec.status = "finished";
        await emit({ type: "RUN_FINISHED" });
      } catch (err) {
        if (isStopped()) {
          rec.status = "stopped";
          await emit({ type: "RUN_FINISHED" });
          return;
        }
        rec.status = "error";
        const msg = err instanceof Error ? err.message : "UNKNOWN_SERVER_ERROR";
        await emit({ type: "RUN_ERROR", code: "RUN_EXECUTION_FAILED", message: msg });
      } finally {
        c.req.raw.signal.removeEventListener("abort", onClientAbort);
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

    // 1. Real stop_run interruption via bound AbortController
    if (action.actionId === "stop_run") {
      let aborted = false;
      if (rec.status === "running") {
        rec.stopRequested = true;
        rec.status = "stopped";
        if (!rec.abortController.signal.aborted) {
          rec.abortController.abort(new Error("RUN_STOPPED_BY_USER"));
          aborted = true;
        }
      }
      return c.json({ ok: true, runId, status: rec.status, aborted });
    }

    // 2. Lock / Unlock cover frame
    if (action.actionId === "lock_cover" || action.actionId === "unlock_cover") {
      const token =
        typeof action.payload.assetToken === "string"
          ? action.payload.assetToken
          : rec.coverAssetToken;
      if (!token) {
        return c.json({ ok: false, code: "MISSING_ASSET_TOKEN" }, 400);
      }
      const frame = rec.payload.frames.find((f) => f.assetToken === token);
      if (!frame) {
        return c.json({ ok: false, code: "FRAME_NOT_FOUND" }, 404);
      }

      if (action.actionId === "lock_cover") {
        frame.locked = true;
        rec.coverAssetToken = token;
        rec.lockedAssets.set(token, {
          locked: true,
          role: "cover",
          ...(frame.manualGrade ? { manualGrade: { ...frame.manualGrade } } : {}),
        });
      } else {
        frame.locked = false;
        rec.lockedAssets.delete(token);
      }

      const ev = store.appendEvent(rec, {
        type: "STATE_DELTA",
        delta: [{ op: "replace", path: "/lockedAssets", value: serializeLockedAssets(rec) }],
      });
      return c.json({
        ok: true,
        runId,
        assetToken: token,
        locked: frame.locked,
        lockedAssets: serializeLockedAssets(rec),
        event: ev,
      });
    }

    // 3. Apply manual darkroom grade to a frame (bounds enforced deterministically)
    if (action.actionId === "apply_manual_grade") {
      const token =
        typeof action.payload.assetToken === "string"
          ? action.payload.assetToken
          : rec.coverAssetToken;
      if (!token) {
        return c.json({ ok: false, code: "MISSING_ASSET_TOKEN" }, 400);
      }
      const frame = rec.payload.frames.find((f) => f.assetToken === token);
      if (!frame) {
        return c.json({ ok: false, code: "FRAME_NOT_FOUND" }, 404);
      }
      const gradeParse = ManualGradeSchema.safeParse(action.payload.manualGrade);
      if (!gradeParse.success) {
        return c.json(
          {
            ok: false,
            code: "INVALID_MANUAL_GRADE",
            details: gradeParse.error.issues.map((i) => `${i.path.join(".")}: ${i.message}`),
          },
          400,
        );
      }
      const clamped = clampGrade(gradeParse.data);
      frame.manualGrade = clamped;
      if (rec.lockedAssets.has(token)) {
        rec.lockedAssets.set(token, {
          ...rec.lockedAssets.get(token)!,
          manualGrade: { ...clamped },
        });
      }

      const ev = store.appendEvent(rec, {
        type: "CUSTOM",
        name: A2UI_NAMESPACE,
        value: {
          updateDataModel: {
            surfaceId: rec.surfaceId,
            path: "/frames",
            op: "replace",
            value: rec.payload.frames.filter((f) => !f.isCulled),
          },
        },
      });
      return c.json({ ok: true, runId, assetToken: token, manualGrade: clamped, event: ev });
    }

    // 4. Patch-in-Place narrative relayout with 100% locked cover & manualGrade protection
    if (action.actionId === "relayout_narrative") {
      const prompt = typeof action.payload.prompt === "string" ? action.payload.prompt.trim() : "";
      if (!prompt) {
        return c.json({ ok: false, code: "MISSING_RELAYOUT_PROMPT" }, 400);
      }

      const eligible = rec.payload.frames.filter((f) => !f.isCulled);
      if (eligible.length === 0 || !rec.coverAssetToken) {
        return c.json({ ok: false, code: "NO_ELIGIBLE_FRAMES" }, 409);
      }

      const lockedCover = rec.lockedAssets.get(rec.coverAssetToken);
      const requestedOverrideCover =
        typeof action.payload.overrideCoverAssetToken === "string"
          ? action.payload.overrideCoverAssetToken
          : null;
      const requestedResetGrade = action.payload.resetManualGrade === true;

      if (
        lockedCover &&
        ((requestedOverrideCover && requestedOverrideCover !== rec.coverAssetToken) ||
          requestedResetGrade)
      ) {
        return c.json(
          {
            ok: false,
            code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
            details: [
              `Locked cover ${rec.coverAssetToken} and its manualGrade cannot be overwritten during relayout.`,
            ],
          },
          400,
        );
      }

      const relayoutPlan = await curator.relayout({
        tripId: rec.payload.tripId,
        prompt,
        currentStyle: rec.narrativeStyle,
        narrativeAnchor: rec.payload.narrativeAnchor,
        lockedCoverToken: lockedCover ? rec.coverAssetToken : null,
        lockedManualGrade: lockedCover?.manualGrade,
        eligibleFrames: eligible,
      });

      const patch = projectRelayoutPatch(
        rec.surfaceId,
        rec.payload,
        rec.coverAssetToken,
        lockedCover,
        relayoutPlan,
      );
      rec.narrativeStyle = relayoutPlan.narrativeStyle;

      const emitted: AgUiEvent[] = [];
      emitted.push(
        store.appendEvent(rec, {
          type: "CUSTOM",
          name: REASONING_NAMESPACE,
          value: { delta: relayoutPlan.reasoningSummary },
        }),
      );
      emitted.push(
        store.appendEvent(rec, {
          type: "STATE_DELTA",
          delta: [
            { op: "replace", path: "/narrativeStyle", value: relayoutPlan.narrativeStyle },
            { op: "add", path: "/whitespaceScale", value: relayoutPlan.whitespaceScale },
          ],
        }),
      );
      for (const dm of patch.dataUpdates) {
        emitted.push(
          store.appendEvent(rec, {
            type: "CUSTOM",
            name: A2UI_NAMESPACE,
            value: {
              updateDataModel: {
                surfaceId: patch.surfaceId,
                path: dm.path,
                op: dm.op,
                value: dm.value,
              },
            },
          }),
        );
      }
      emitted.push(
        store.appendEvent(rec, {
          type: "CUSTOM",
          name: A2UI_NAMESPACE,
          value: {
            updateComponents: {
              surfaceId: patch.surfaceId,
              components: patch.components,
            },
          },
        }),
      );

      return c.json({
        ok: true,
        runId,
        surfaceId: patch.surfaceId,
        narrativeStyle: relayoutPlan.narrativeStyle,
        whitespaceScale: relayoutPlan.whitespaceScale,
        preservedCoverToken: patch.preservedCoverToken,
        preservedManualGrade: patch.preservedManualGrade,
        assistantSummary: relayoutPlan.assistantSummary,
        events: emitted,
      });
    }

    // 4b. RFC 6902 Patch-in-Place Artboard relayout (`foliozero.artboard.v1`) with 100% locked hero & manualGrade protection
    if (action.actionId === "relayout_artboard") {
      const prompt = typeof action.payload.prompt === "string" ? action.payload.prompt.trim() : "";
      if (!prompt) {
        return c.json({ ok: false, code: "MISSING_RELAYOUT_PROMPT" }, 400);
      }

      const eligible = rec.payload.frames.filter((f) => !f.isCulled);
      if (eligible.length === 0 || !rec.coverAssetToken) {
        return c.json({ ok: false, code: "NO_ELIGIBLE_FRAMES" }, 409);
      }

      const lockedCover = rec.lockedAssets.get(rec.coverAssetToken);
      const requestedOverrideCover =
        typeof action.payload.overrideCoverAssetToken === "string"
          ? action.payload.overrideCoverAssetToken
          : null;
      const requestedResetGrade = action.payload.resetManualGrade === true;

      if (
        lockedCover &&
        ((requestedOverrideCover && requestedOverrideCover !== rec.coverAssetToken) ||
          requestedResetGrade)
      ) {
        return c.json(
          {
            ok: false,
            code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
            details: [
              `Locked hero ${rec.coverAssetToken} and its manualGrade cannot be overwritten during artboard relayout.`,
            ],
          },
          400,
        );
      }

      const relayoutFn =
        curator.relayoutArtboard?.bind(curator) ??
        fallbackArtboardCurator.relayoutArtboard.bind(fallbackArtboardCurator);

      const relayoutOutcome = await relayoutFn({
        tripId: rec.payload.tripId,
        prompt,
        currentDocument: rec.artboardDocument ?? null,
        narrativeAnchor: rec.payload.narrativeAnchor,
        lockedCoverToken: lockedCover ? rec.coverAssetToken : null,
        lockedManualGrade: lockedCover?.manualGrade,
        eligibleFrames: eligible,
      });

      const verified = normalizeAndVerifyFreeformArtboard(
        relayoutOutcome.rawDocument,
        rec.payload,
        lockedCover ? { assetToken: rec.coverAssetToken, record: lockedCover } : null,
      );

      const prevDoc = rec.artboardDocument ?? null;
      const hadExistingArtboard = Boolean(prevDoc);
      const patches = computeArtboardRFC6902Patches(prevDoc, verified.document);
      const axes = (verified.document.direction as Record<string, any> | undefined)?.axes;
      const layoutConcept = String(axes?.layout ?? "freeform");
      const paletteConcept = String(axes?.palette ?? "custom");

      rec.coverAssetToken = verified.heroAssetToken;
      rec.artboardLayoutConcept = layoutConcept;
      rec.artboardPaletteConcept = paletteConcept;
      rec.artboardDocument = verified.document;

      const emitted: AgUiEvent[] = [];
      emitted.push(
        store.appendEvent(rec, {
          type: "CUSTOM",
          name: REASONING_NAMESPACE,
          value: { delta: relayoutOutcome.reasoningSummary },
        }),
      );
      emitted.push(
        store.appendEvent(rec, {
          type: "STATE_DELTA",
          delta: [
            { op: "replace", path: "/artboardLayoutConcept", value: layoutConcept },
            { op: "replace", path: "/artboardPaletteConcept", value: paletteConcept },
          ],
        }),
      );
      emitted.push(
        store.appendEvent(rec, {
          type: "CUSTOM",
          name: ARTBOARD_NAMESPACE,
          value: hadExistingArtboard
            ? {
                patchArtboard: {
                  surfaceId: rec.surfaceId,
                  patches,
                },
              }
            : {
                updateArtboard: {
                  surfaceId: rec.surfaceId,
                  document: verified.document,
                },
              },
        }),
      );

      return c.json({
        ok: true,
        runId,
        surfaceId: rec.surfaceId,
        layoutConcept,
        paletteConcept,
        preservedCoverToken: lockedCover ? rec.coverAssetToken : verified.heroAssetToken,
        preservedManualGrade: lockedCover?.manualGrade ?? null,
        assistantSummary: relayoutOutcome.assistantSummary,
        document: verified.document,
        patches,
        events: emitted,
      });
    }

    // 4c. Page-granular RFC 6902 Patch-in-Place ArtboardDeck relayout (`patchArtboardDeck`) with Page 1 locked cover protection
    if (action.actionId === "relayout_artboard_deck") {
      const prompt = typeof action.payload.prompt === "string" ? action.payload.prompt.trim() : "";
      if (!prompt) {
        return c.json({ ok: false, code: "MISSING_RELAYOUT_PROMPT" }, 400);
      }

      const eligible = rec.payload.frames.filter((f) => !f.isCulled);
      if (eligible.length === 0 || !rec.coverAssetToken) {
        return c.json({ ok: false, code: "NO_ELIGIBLE_FRAMES" }, 409);
      }

      const lockedCover = rec.lockedAssets.get(rec.coverAssetToken);
      const requestedOverrideCover =
        typeof action.payload.overrideCoverAssetToken === "string"
          ? action.payload.overrideCoverAssetToken
          : null;
      const requestedResetGrade = action.payload.resetManualGrade === true;

      if (
        lockedCover &&
        ((requestedOverrideCover && requestedOverrideCover !== rec.coverAssetToken) ||
          requestedResetGrade)
      ) {
        return c.json(
          {
            ok: false,
            code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN",
            details: [
              `Locked cover ${rec.coverAssetToken} and its manualGrade cannot be overwritten on Page 1 during deck relayout.`,
            ],
          },
          400,
        );
      }

      const relayoutDeckFn =
        curator.relayoutArtboardDeck?.bind(curator) ??
        fallbackArtboardCurator.relayoutArtboardDeck.bind(fallbackArtboardCurator);

      const relayoutOutcome = await relayoutDeckFn({
        tripId: rec.payload.tripId,
        prompt,
        currentDeck: rec.artboardDeck ?? null,
        narrativeAnchor: rec.payload.narrativeAnchor,
        lockedCoverToken: lockedCover ? rec.coverAssetToken : null,
        lockedManualGrade: lockedCover?.manualGrade,
        eligibleFrames: eligible,
      });

      const verified = normalizeAndVerifyFreeformArtboardDeck(
        relayoutOutcome.rawDeck,
        rec.payload,
        lockedCover ? { assetToken: rec.coverAssetToken, record: lockedCover } : null,
      );

      const prevDeck = rec.artboardDeck ?? null;
      const hadExistingDeck = Boolean(prevDeck);
      const patches = computeArtboardDeckRFC6902Patches(prevDeck, verified.deck);
      const deckConcept = String(verified.deck.concept ?? "freeform-deck");

      rec.coverAssetToken = verified.coverAssetToken;
      rec.artboardDeckConcept = deckConcept;
      rec.artboardDeck = verified.deck;

      const emitted: AgUiEvent[] = [];
      emitted.push(
        store.appendEvent(rec, {
          type: "CUSTOM",
          name: REASONING_NAMESPACE,
          value: { delta: relayoutOutcome.reasoningSummary },
        }),
      );
      emitted.push(
        store.appendEvent(rec, {
          type: "STATE_DELTA",
          delta: [
            { op: "replace", path: "/artboardDeckConcept", value: deckConcept },
            { op: "replace", path: "/artboardDeckPageCount", value: verified.pageCount },
          ],
        }),
      );
      emitted.push(
        store.appendEvent(rec, {
          type: "CUSTOM",
          name: ARTBOARD_NAMESPACE,
          value: hadExistingDeck
            ? {
                patchArtboardDeck: {
                  surfaceId: rec.surfaceId,
                  patches,
                },
              }
            : {
                updateArtboardDeck: {
                  surfaceId: rec.surfaceId,
                  deck: verified.deck,
                },
              },
        }),
      );

      return c.json({
        ok: true,
        runId,
        surfaceId: rec.surfaceId,
        deckConcept,
        pageCount: verified.pageCount,
        preservedCoverToken: lockedCover ? rec.coverAssetToken : verified.coverAssetToken,
        preservedManualGrade: lockedCover?.manualGrade ?? null,
        assistantSummary: relayoutOutcome.assistantSummary,
        deck: verified.deck,
        patches,
        events: emitted,
      });
    }

    // 5. Deterministic group grading strategy (auto-excludes night_scene & portrait)
    if (action.actionId === "grade_strategy") {
      const refToken =
        typeof action.payload.referenceAssetToken === "string"
          ? action.payload.referenceAssetToken
          : rec.coverAssetToken;
      if (!refToken) {
        return c.json({ ok: false, code: "MISSING_REFERENCE_FRAME" }, 400);
      }
      const refFrame = rec.payload.frames.find((f) => f.assetToken === refToken);
      if (!refFrame) {
        return c.json({ ok: false, code: "FRAME_NOT_FOUND" }, 404);
      }

      const referenceGrade =
        action.payload.referenceGrade !== undefined
          ? clampGrade(action.payload.referenceGrade as Record<string, number>)
          : refFrame.manualGrade ?? { tempDeltaK: 0, contrast: 0, fade: 0, grain: 0 };

      const userExcludedAssetTokens = Array.isArray(action.payload.userExcludedAssetTokens)
        ? action.payload.userExcludedAssetTokens.filter((t): t is string => typeof t === "string")
        : [];

      const plan = computeGroupGradePlan(rec.payload.frames, refToken, {
        referenceGrade,
        includeIndoor: action.payload.includeIndoor === true,
        userExcludedAssetTokens,
      });

      let undoSnapshotId: string | null = null;
      if (action.payload.apply === true) {
        const applied = applyGradePlanWithUndo(rec.payload.frames, plan);
        rec.payload.frames = applied.nextFrames;
        rec.undoSnapshots.push(applied.undoSnapshot);
        undoSnapshotId = applied.undoSnapshot.snapshotId;
      }

      const ev = store.appendEvent(rec, {
        type: "CUSTOM",
        name: A2UI_NAMESPACE,
        value: {
          updateDataModel: {
            surfaceId: rec.surfaceId,
            path: "/gradeStrategy",
            op: "replace",
            value: plan,
          },
        },
      });

      return c.json({
        ok: true,
        runId,
        applied: action.payload.apply === true,
        undoSnapshotId,
        gradeStrategy: plan,
        event: ev,
      });
    }

    // 6. Undo last applied group grade snapshot
    if (action.actionId === "undo_grade") {
      const snapshot = rec.undoSnapshots.pop();
      if (!snapshot) {
        return c.json({ ok: false, code: "NO_UNDO_SNAPSHOT_AVAILABLE" }, 409);
      }
      rec.payload.frames = undoGradePlan(rec.payload.frames, snapshot);
      const ev = store.appendEvent(rec, {
        type: "CUSTOM",
        name: A2UI_NAMESPACE,
        value: {
          updateDataModel: {
            surfaceId: rec.surfaceId,
            path: "/frames",
            op: "replace",
            value: rec.payload.frames.filter((f) => !f.isCulled),
          },
        },
      });
      return c.json({
        ok: true,
        runId,
        restoredSnapshotId: snapshot.snapshotId,
        affectedTokens: snapshot.affectedTokens,
        event: ev,
      });
    }

    // 7. Cull / restore frame
    if (action.actionId === "cull_frame" || action.actionId === "restore_frame") {
      const token = typeof action.payload.assetToken === "string" ? action.payload.assetToken : "";
      if (!token) {
        return c.json({ ok: false, code: "MISSING_ASSET_TOKEN" }, 400);
      }
      const frame = rec.payload.frames.find((f) => f.assetToken === token);
      if (!frame) {
        return c.json({ ok: false, code: "FRAME_NOT_FOUND" }, 404);
      }
      if (action.actionId === "cull_frame" && rec.lockedAssets.has(token)) {
        return c.json({ ok: false, code: "LOCKED_FRAME_OVERWRITE_FORBIDDEN" }, 400);
      }
      frame.isCulled = action.actionId === "cull_frame";

      const ev = store.appendEvent(rec, {
        type: "CUSTOM",
        name: A2UI_NAMESPACE,
        value: {
          updateDataModel: {
            surfaceId: rec.surfaceId,
            path: "/frames",
            op: "replace",
            value: rec.payload.frames.filter((f) => !f.isCulled),
          },
        },
      });
      return c.json({
        ok: true,
        runId,
        assetToken: token,
        isCulled: frame.isCulled,
        event: ev,
      });
    }

    return c.json({ ok: true, runId, acceptedAction: action.actionId, status: rec.status });
  });

  /**
   * Export recorded AG-UI 1.0 / A2UI v1.0 / Artboard v1.0 JSONL replay for offline demos & Inspector timeline.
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
  registerMcpRoutes(app, { curator });

  return { app, store };
}
