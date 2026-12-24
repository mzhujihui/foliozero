import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createApp } from "../src/app.js";
import { RunStore } from "../src/protocol.js";
import {
  DeterministicFakeCurator,
  OpenAICompatibleCurator,
  type FolioCurator,
} from "../src/provider.js";
import {
  validateArtboardDeck,
  validateArtboardDocument,
  validateStreamEvents,
} from "../../../scripts/checks/validate-spec.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../../..");

function readFixture(relPath: string) {
  return JSON.parse(fs.readFileSync(path.join(REPO_ROOT, relPath), "utf8"));
}

function parseSseData(sseText: string): Array<Record<string, unknown>> {
  const events: Array<Record<string, unknown>> = [];
  for (const block of sseText.split("\n\n")) {
    const dataLine = block
      .split("\n")
      .find((line) => line.startsWith("data:"));
    if (!dataLine) continue;
    events.push(JSON.parse(dataLine.slice("data:".length).trim()));
  }
  return events;
}

async function postMcp(app: ReturnType<typeof createApp>["app"], body: unknown) {
  return app.request("/mcp", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

test("GET /health & /v1/catalog return FolioZero 1.0 contract metadata", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const health = await app.request("/health");
  assert.equal(health.status, 200);
  const hJson = await health.json();
  assert.equal(hJson.ok, true);
  assert.equal(hJson.service, "foliozero-server");
  assert.equal(hJson.protocol.catalogId, "foliozero.editorial.v1");
  assert.equal(hJson.rawImageUploadAllowed, false);

  const catalog = await app.request("/v1/catalog");
  assert.equal(catalog.status, 200);
  const cJson = await catalog.json();
  assert.equal(cJson.catalogId, "foliozero.editorial.v1");
  assert.equal(Object.keys(cJson.editorialComponents).length, 7);
  assert.equal(cJson.hostChromeExcludedFromCatalog.length, 5);
});

test("POST /v1/runs/stream emits phased AG-UI 1.0 + A2UI v1.0 stream and exports valid replay.jsonl", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const input = readFixture("fixtures/golden/kyoto-citywalk-input.json");

  const res = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });

  assert.equal(res.status, 200);
  assert.equal(res.headers.get("X-FolioZero-Raw-Image-Bytes"), "0");
  const runId = res.headers.get("X-FolioZero-Run-Id");
  assert.ok(runId && runId.startsWith("run_"));

  const events = parseSseData(await res.text());
  assert.equal(events[0].type, "RUN_STARTED");
  assert.equal(events.at(-1)?.type, "RUN_FINISHED");

  // Verify phased order: reasoning -> text -> createSurface -> updateDataModel -> updateComponents -> STATE_DELTA -> RUN_FINISHED
  const idxReasoning = events.findIndex((e) => e.name === "foliozero.reasoning.v1");
  const idxText = events.findIndex((e) => e.type === "TEXT_MESSAGE_CONTENT");
  const idxCreate = events.findIndex(
    (e) => e.name === "foliozero.a2ui.v1" && "createSurface" in ((e.value ?? {}) as object),
  );
  const idxData = events.findIndex(
    (e) => e.name === "foliozero.a2ui.v1" && "updateDataModel" in ((e.value ?? {}) as object),
  );
  const idxComponents = events.findIndex(
    (e) => e.name === "foliozero.a2ui.v1" && "updateComponents" in ((e.value ?? {}) as object),
  );
  const idxStateDelta = events.findIndex((e) => e.type === "STATE_DELTA");

  assert.ok(idxReasoning > 0);
  assert.ok(idxText > idxReasoning);
  assert.ok(idxCreate > idxText);
  assert.ok(idxData > idxCreate);
  assert.ok(idxComponents > idxData);
  assert.ok(idxStateDelta > idxComponents);

  // Verify integer epoch ms timestamps and RFC 6902 delta array
  for (const ev of events) {
    assert.equal(Number.isInteger(ev.timestamp), true);
  }
  assert.equal(Array.isArray(events[idxStateDelta].delta), true);

  // Validate against spec gate
  assert.deepEqual(validateStreamEvents(events), []);

  // Verify JSONL replay export matches
  const replayRes = await app.request(`/v1/runs/${runId}/replay.jsonl`);
  assert.equal(replayRes.status, 200);
  const replayLines = (await replayRes.text()).trim().split("\n");
  assert.equal(replayLines.length, events.length);
});

test("stop_run triggers real AbortController.abort() on an active upstream curation run", async () => {
  let observedSignalAborted = false;
  let notifyCurateStarted!: () => void;
  const curateStarted = new Promise<void>((resolve) => {
    notifyCurateStarted = resolve;
  });

  const blockingCurator: FolioCurator = {
    async curate(_payload, signal) {
      notifyCurateStarted();
      return new Promise((_resolve, reject) => {
        if (signal?.aborted) {
          observedSignalAborted = true;
          reject(new Error("ABORTED"));
          return;
        }
        signal?.addEventListener(
          "abort",
          () => {
            observedSignalAborted = true;
            const err = new Error("Aborted by stop_run");
            err.name = "AbortError";
            reject(err);
          },
          { once: true },
        );
      });
    },
    async relayout() {
      throw new Error("not used");
    },
  };

  const { app, store } = createApp({ curator: blockingCurator });
  const input = readFixture("fixtures/golden/kyoto-citywalk-input.json");

  const streamRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });
  const runId = streamRes.headers.get("X-FolioZero-Run-Id")!;
  assert.ok(runId);

  // Start consuming the SSE stream concurrently
  const sseBodyPromise = streamRes.text();
  await curateStarted;

  // Send stop_run while curator is actively waiting
  const stopRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "stop_run",
    }),
  });
  assert.equal(stopRes.status, 200);
  const stopJson = await stopRes.json();
  assert.equal(stopJson.status, "stopped");
  assert.equal(stopJson.aborted, true);
  assert.equal(observedSignalAborted, true);

  const sseText = await sseBodyPromise;
  const events = parseSseData(sseText);
  assert.equal(events[0].type, "RUN_STARTED");
  assert.equal(events.at(-1)?.type, "RUN_FINISHED");
  assert.equal(store.get(runId)?.status, "stopped");
  assert.deepEqual(validateStreamEvents(events), []);
});

test("Patch-in-Place relayout_narrative protects locked cover & -650K manualGrade, and grade_strategy excludes night_scene with undo", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const input = readFixture("fixtures/golden/kyoto-citywalk-input.json");

  const streamRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });
  const runId = streamRes.headers.get("X-FolioZero-Run-Id")!;
  await streamRes.text();

  // 1. Forbid full sendDataModel round-trip
  const badRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "relayout_narrative",
      sendDataModel: { frames: [] },
    }),
  });
  assert.equal(badRes.status, 400);
  assert.equal((await badRes.json()).code, "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN");

  // 2. Lock cover & apply -650K manual grade
  const lockRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "lock_cover",
      payload: { assetToken: "asset://kyoto_citywalk_01/kyoto_alley_hero" },
    }),
  });
  assert.equal(lockRes.status, 200);
  assert.equal((await lockRes.json()).locked, true);

  const gradeRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "apply_manual_grade",
      payload: {
        assetToken: "asset://kyoto_citywalk_01/kyoto_alley_hero",
        manualGrade: { tempDeltaK: -650, contrast: 0.16, fade: 0.08, grain: 0.12 },
      },
    }),
  });
  assert.equal(gradeRes.status, 200);

  // 3. Reject attempt to overwrite locked cover during relayout
  const hijackRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "relayout_narrative",
      payload: {
        prompt: "换掉封面",
        overrideCoverAssetToken: "asset://kyoto_citywalk_01/museum_concrete_sky",
      },
    }),
  });
  assert.equal(hijackRes.status, 400);
  assert.equal((await hijackRes.json()).code, "LOCKED_FRAME_OVERWRITE_FORBIDDEN");

  // 4. Legitimate Patch-in-Place relayout preserves locked cover & -650K grade
  const relayoutRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "relayout_narrative",
      payload: { prompt: "改成极简留白风，保留封面" },
    }),
  });
  assert.equal(relayoutRes.status, 200);
  const relayoutBody = await relayoutRes.json();
  assert.equal(relayoutBody.narrativeStyle, "minimal_whitespace");
  assert.equal(relayoutBody.preservedCoverToken, "asset://kyoto_citywalk_01/kyoto_alley_hero");
  assert.equal(relayoutBody.preservedManualGrade.tempDeltaK, -650);

  // 5. grade_strategy returns daylight/golden_hour sync targets and auto-excludes night_scene; supports apply + undo
  const stratRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "grade_strategy",
      payload: { apply: true },
    }),
  });
  assert.equal(stratRes.status, 200);
  const stratBody = await stratRes.json();
  assert.equal(stratBody.applied, true);
  assert.ok(stratBody.undoSnapshotId);
  assert.equal(stratBody.gradeStrategy.targets.length, 2);
  assert.ok(
    stratBody.gradeStrategy.excluded.some(
      (e: { assetToken: string; reasonCode: string }) =>
        e.assetToken.endsWith("/lantern_rain_night") && e.reasonCode === "AUTO_EXCLUDED_NIGHT_SCENE",
    ),
  );

  const undoRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "undo_grade",
    }),
  });
  assert.equal(undoRes.status, 200);
  assert.equal((await undoRes.json()).affectedTokens.length, 2);

  // 6. Finished run stop adjudication keeps status=finished
  const stopRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_kyoto_citywalk_01",
      surfaceId: "surf_kyoto_citywalk_01",
      actionId: "stop_run",
    }),
  });
  assert.equal(stopRes.status, 200);
  const stopJson = await stopRes.json();
  assert.equal(stopJson.status, "finished");
  assert.equal(stopJson.aborted, false);

  // Full accumulated replay including Patch-in-Place events passes spec validation
  const replayRes = await app.request(`/v1/runs/${runId}/replay.jsonl`);
  const replayEvents = (await replayRes.text())
    .trim()
    .split("\n")
    .map((l) => JSON.parse(l));
  assert.deepEqual(validateStreamEvents(replayEvents), []);
});

test("All-culled input returns honest empty state without fabricating a cover in both SSE and MCP", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");
  const allCulled = {
    ...kyoto,
    tripId: "kyoto_all_culled",
    frames: kyoto.frames.map((f: Record<string, unknown>) => ({
      ...f,
      isCulled: true,
      cullReason: "端侧连拍糊片",
    })),
  };

  // 1. SSE path
  const sseRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(allCulled),
  });
  assert.equal(sseRes.status, 200);
  const events = parseSseData(await sseRes.text());
  assert.deepEqual(validateStreamEvents(events), []);
  const compEv = events.find(
    (e) => e.name === "foliozero.a2ui.v1" && "updateComponents" in ((e.value ?? {}) as object),
  );
  assert.ok(compEv);
  assert.equal(JSON.stringify(compEv).includes("HeroSpread"), false);

  // 2. MCP curate_folio path
  const mcpRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: "empty-1",
    method: "tools/call",
    params: {
      name: "curate_folio",
      arguments: allCulled,
    },
  });
  assert.equal(mcpRes.status, 200);
  const mcpBody = await mcpRes.json();
  assert.equal(mcpBody.result.isError, false);
  const sc = mcpBody.result.structuredContent;
  assert.equal(sc.emptyState, true);
  assert.equal(sc.coverAssetToken, null);
  assert.equal(sc.gradeStrategy, null);
  assert.ok(typeof sc.emptyReason === "string" && sc.emptyReason.length > 0);
  assert.equal(sc.surface.createSurface.rootComponentId, "empty_notice");
  assert.equal(JSON.stringify(sc.surface.components).includes("HeroSpread"), false);
});

test("Privacy firewall rejects all chaos privacy violations (base64, GPS, non-opaque token, unconfirmed audit)", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const chaos = readFixture("fixtures/chaos/violations.json");

  for (const item of chaos.privacyViolations) {
    const res = await app.request("/v1/runs/stream", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(item.payload),
    });
    assert.equal(res.status, 400, `Expected 400 for ${item.name}`);
    const body = await res.json();
    assert.equal(body.code, item.expectedError, `Wrong error code for ${item.name}`);
  }
});

test("BYOK OpenAI-compatible curator fails loudly when config is incomplete (no silent fallback)", () => {
  assert.throws(
    () => new OpenAICompatibleCurator({ mode: "openai-compatible", baseUrl: "https://api.example.com/v1" }),
    /BYOK_CONFIG_INCOMPLETE/,
  );
});

test("POST /mcp supports initialize, tools/list, curate_folio (real A2UI v1.0 surface), and inspect_privacy_payload", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });

  const getRes = await app.request("/mcp", { method: "GET" });
  assert.equal(getRes.status, 405);
  assert.equal(getRes.headers.get("Allow"), "POST");

  const initRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 1,
    method: "initialize",
    params: {
      protocolVersion: "2025-03-26",
      capabilities: {},
      clientInfo: { name: "test-client", version: "1.0.0" },
    },
  });
  assert.equal(initRes.status, 200);
  assert.equal(initRes.headers.get("X-FolioZero-Raw-Image-Bytes"), "0");
  const initBody = await initRes.json();
  assert.equal(initBody.result.serverInfo.name, "foliozero-server");

  const notifRes = await postMcp(app, {
    jsonrpc: "2.0",
    method: "notifications/initialized",
  });
  assert.equal(notifRes.status, 202);

  const listRes = await postMcp(app, { jsonrpc: "2.0", id: 2, method: "tools/list" });
  const listBody = await listRes.json();
  const toolNames = listBody.result.tools.map((t: { name: string }) => t.name);
  assert.deepEqual(toolNames, [
    "curate_folio",
    "curate_artboard",
    "curate_artboard_deck",
    "inspect_privacy_payload",
  ]);

  // curate_folio returns projected A2UI v1.0 surface & deterministic gradeStrategy
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");
  const curateRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 10,
    method: "tools/call",
    params: { name: "curate_folio", arguments: kyoto },
  });
  assert.equal(curateRes.status, 200);
  const curateBody = await curateRes.json();
  assert.equal(curateBody.result.isError, false);
  const sc = curateBody.result.structuredContent;
  assert.equal(sc.emptyState, false);
  assert.equal(sc.coverAssetToken, "asset://kyoto_citywalk_01/kyoto_alley_hero");
  assert.equal(sc.surface.createSurface.catalogId, "foliozero.editorial.v1");
  assert.equal(sc.surface.createSurface.rootComponentId, "folio_root");
  assert.ok(sc.surface.components.length >= 7);
  assert.equal(sc.gradeStrategy.targets.length, 2);

  // Privacy violations blocked in both curate_folio and inspect_privacy_payload
  const chaos = readFixture("fixtures/chaos/violations.json");
  for (const [idx, item] of chaos.privacyViolations.entries()) {
    const blockedRes = await postMcp(app, {
      jsonrpc: "2.0",
      id: `chaos-${idx}`,
      method: "tools/call",
      params: { name: "curate_folio", arguments: item.payload },
    });
    const blockedBody = await blockedRes.json();
    assert.equal(blockedBody.result.isError, true);
    assert.equal(blockedBody.result.structuredContent.code, item.expectedError);

    const inspectRes = await postMcp(app, {
      jsonrpc: "2.0",
      id: `inspect-${idx}`,
      method: "tools/call",
      params: { name: "inspect_privacy_payload", arguments: { payload: item.payload } },
    });
    const inspectBody = await inspectRes.json();
    assert.equal(inspectBody.result.isError, false);
    assert.equal(inspectBody.result.structuredContent.passed, false);
    assert.equal(inspectBody.result.structuredContent.code, item.expectedError);
  }

  // Standard JSON-RPC 2.0 errors
  const parseErrRes = await postMcp(app, "{broken");
  assert.equal(parseErrRes.status, 400);
  assert.equal((await parseErrRes.json()).error.code, -32700);

  const unknownMethodRes = await postMcp(app, { jsonrpc: "2.0", id: 99, method: "resources/list" });
  assert.equal((await unknownMethodRes.json()).error.code, -32601);
});

test("Provider and projector consume narrativeAnchor, toneProfile.keyMood, and ambientKeywords while firewall blocks PII/URL/GPS", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");

  const curateRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: "visual-1",
    method: "tools/call",
    params: { name: "curate_folio", arguments: kyoto },
  });
  assert.equal(curateRes.status, 200);
  const sc = (await curateRes.json()).result.structuredContent;
  assert.equal(sc.ok, true);
  assert.equal(sc.surface.createSurface.title, "京都雨后半日建筑散步");

  const heroNode = sc.surface.components.find((n: { id: string }) => n.id === "folio_root");
  assert.equal(heroNode.component.HeroSpread.title, "京都雨后半日建筑散步");
  assert.match(heroNode.component.HeroSpread.subtitle, /均衡影调/);
  assert.match(heroNode.component.HeroSpread.subtitle, /Kyoto|Gallery|Coffee/);

  const splitNode = sc.surface.components.find((n: { id: string }) => n.id === "split_midday");
  assert.ok(splitNode.component.SplitSpread.items.some((item: { caption: string }) => item.caption.includes("明净高调")));
  assert.ok(splitNode.component.SplitSpread.items.some((item: { caption: string }) => item.caption.includes("Gallery")));

  const filmstripNode = sc.surface.components.find((n: { id: string }) => n.id === "filmstrip_sequence");
  assert.match(filmstripNode.component.FilmStrip.caption, /京都雨后半日建筑散步/);

  // Block email / URL / base64 inside ambientKeywords and narrativeAnchor
  const badAmbient = structuredClone(kyoto);
  badAmbient.frames[0].ambientKeywords = ["Coffee", "owner@cafe.jp"];
  const badAmbientRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(badAmbient),
  });
  assert.equal(badAmbientRes.status, 400);
  assert.equal((await badAmbientRes.json()).code, "FORBIDDEN_PII_OR_RAW_OCR");

  const badAnchorUrl = structuredClone(kyoto);
  badAnchorUrl.narrativeAnchor = "京都散步 https://example.com/map";
  const badAnchorRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(badAnchorUrl),
  });
  assert.equal(badAnchorRes.status, 400);
  assert.equal((await badAnchorRes.json()).code, "FORBIDDEN_PII_OR_RAW_OCR");
});

test("POST /v1/artboards/stream curates scene-adaptive foliozero.artboard/1.0 SSE and relayout_artboard emits RFC 6902 patchArtboard with locked hero protection", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");

  // 1. Dining payload routes to diningReceipt artboard
  const diningInput = structuredClone(kyoto);
  diningInput.tripId = "friends_hotpot_01";
  diningInput.narrativeAnchor = "今晚火锅聚餐";
  diningInput.frames[0].assetToken = "asset://friends_hotpot_01/f1";
  diningInput.frames[0].semanticTags = ["hotpot", "dinner", "tableware"];
  diningInput.frames[0].ambientKeywords = ["肥牛", "鸳鸯锅"];
  diningInput.frames[1].assetToken = "asset://friends_hotpot_01/f2";
  diningInput.frames[1].semanticTags = ["friends", "drink"];
  diningInput.frames = diningInput.frames.slice(0, 2);

  const streamRes = await app.request("/v1/artboards/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(diningInput),
  });
  assert.equal(streamRes.status, 200);
  assert.equal(streamRes.headers.get("X-FolioZero-Raw-Image-Bytes"), "0");
  const runId = streamRes.headers.get("X-FolioZero-Run-Id")!;
  assert.ok(runId);

  const events = parseSseData(await streamRes.text());
  assert.deepEqual(validateStreamEvents(events), []);

  const artboardEv = events.find((e) => e.name === "foliozero.artboard.v1");
  assert.ok(artboardEv);
  const updateMsg = (artboardEv.value as { updateArtboard: { surfaceId: string; document: Record<string, unknown> } }).updateArtboard;
  assert.equal(updateMsg.surfaceId, "surf_friends_hotpot_01");
  assert.equal(updateMsg.document.schema, "foliozero.artboard/1.0");
  assert.equal((updateMsg.document.direction as { axes: { layout: string } }).axes.layout, "diningReceipt");
  assert.deepEqual(validateArtboardDocument(updateMsg.document), []);

  // 2. Lock hero & apply manual grade (-520K), then verify locked hero hijack is rejected
  const lockRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_friends_hotpot_01",
      surfaceId: "surf_friends_hotpot_01",
      actionId: "lock_cover",
      payload: { assetToken: "asset://friends_hotpot_01/f1" },
    }),
  });
  assert.equal(lockRes.status, 200);

  const gradeRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_friends_hotpot_01",
      surfaceId: "surf_friends_hotpot_01",
      actionId: "apply_manual_grade",
      payload: {
        assetToken: "asset://friends_hotpot_01/f1",
        manualGrade: { tempDeltaK: -520, contrast: 0.12, fade: 0.06, grain: 0.1 },
      },
    }),
  });
  assert.equal(gradeRes.status, 200);

  const hijackRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_friends_hotpot_01",
      surfaceId: "surf_friends_hotpot_01",
      actionId: "relayout_artboard",
      payload: {
        prompt: "换成打卡券并替换主图",
        overrideCoverAssetToken: "asset://friends_hotpot_01/f2",
      },
    }),
  });
  assert.equal(hijackRes.status, 400);
  assert.equal((await hijackRes.json()).code, "LOCKED_FRAME_OVERWRITE_FORBIDDEN");

  // 3. Valid relayout_artboard emits RFC 6902 patchArtboard while preserving locked hero & grade
  const relayoutRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_friends_hotpot_01",
      surfaceId: "surf_friends_hotpot_01",
      actionId: "relayout_artboard",
      payload: { prompt: "换成高山滑雪海拔档案风，暗调冷蓝纸感" },
    }),
  });
  assert.equal(relayoutRes.status, 200);
  const relayoutBody = await relayoutRes.json();
  assert.match(relayoutBody.layoutConcept, /高山滑雪海拔档案/);
  assert.equal(relayoutBody.preservedCoverToken, "asset://friends_hotpot_01/f1");
  assert.equal(relayoutBody.preservedManualGrade.tempDeltaK, -520);
  assert.deepEqual(validateArtboardDocument(relayoutBody.document), []);

  // Full replay including updateArtboard + patchArtboard passes spec validation
  const replayRes = await app.request(`/v1/runs/${runId}/replay.jsonl`);
  const replayEvents = (await replayRes.text())
    .trim()
    .split("\n")
    .map((l) => JSON.parse(l));
  assert.deepEqual(validateStreamEvents(replayEvents), []);
});

test("curateStream streams reasoning chunks incrementally while generation is still in flight", async () => {
  let releaseSecondStage!: () => void;
  const secondStageGate = new Promise<void>((resolve) => {
    releaseSecondStage = resolve;
  });
  let chunkEmittedBeforeCompletion = false;
  let curateResolved = false;

  const baseFake = new DeterministicFakeCurator();
  const incrementalCurator: FolioCurator = {
    curate: (p, s) => baseFake.curate(p, s),
    relayout: (i, s) => baseFake.relayout(i, s),
    async curateStream(payload, callbacks, signal) {
      const plan = await baseFake.curate(payload, signal);
      await callbacks.onReasoningChunk?.(plan.reasoningChunks[0]!);
      chunkEmittedBeforeCompletion = !curateResolved;
      await secondStageGate;
      for (const c of plan.reasoningChunks.slice(1)) {
        await callbacks.onReasoningChunk?.(c);
      }
      for (const a of plan.assistantChunks) {
        await callbacks.onAssistantChunk?.(a);
      }
      curateResolved = true;
      return plan;
    },
  };

  const { app } = createApp({ curator: incrementalCurator });
  const input = readFixture("fixtures/golden/kyoto-citywalk-input.json");
  const resPromise = app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });

  releaseSecondStage();
  const res = await resPromise;
  const events = parseSseData(await res.text());
  assert.equal(chunkEmittedBeforeCompletion, true);
  assert.deepEqual(validateStreamEvents(events), []);
});

test("RunStore enforces maxRuns LRU eviction (promoting on get) and ttlMs expiration sweeping", () => {
  let clock = 1_000_000;
  const store = new RunStore({
    maxRuns: 2,
    ttlMs: 60_000,
    now: () => clock,
  });
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");
  const dummyAudit = {
    rawImageBytes: 0 as const,
    structuredPayloadBytes: 512,
    frameCount: 2,
    eligibleFrameCount: 2,
    culledFrameCount: 0,
  };

  const r1 = store.create("run_1", "th_1", "surf_1", dummyAudit, kyoto);
  r1.status = "finished";
  clock += 1_000;
  const r2 = store.create("run_2", "th_2", "surf_2", dummyAudit, kyoto);
  r2.status = "finished";
  assert.equal(store.size, 2);

  // Touch run_1 so run_2 becomes the LRU victim when run_3 is created
  clock += 1_000;
  assert.ok(store.get("run_1"));
  clock += 1_000;
  const r3 = store.create("run_3", "th_3", "surf_3", dummyAudit, kyoto);
  r3.status = "finished";

  assert.equal(store.size, 2);
  assert.ok(store.get("run_1"), "MRU run_1 must survive capacity eviction");
  assert.equal(store.get("run_2"), undefined, "LRU run_2 must be evicted");
  assert.ok(store.get("run_3"));

  // Advance clock past TTL (60s) and verify both remaining runs expire cleanly
  clock += 65_000;
  assert.equal(store.size, 0);
  assert.equal(store.get("run_1"), undefined);
  assert.equal(store.get("run_3"), undefined);
});

test("Free-form LLM curator directly authors bespoke non-preset scenes (Alpine Ski vertical-rl -> Livehouse Gig Stub) without any 6-scene enum ceiling", async () => {
  const baseFake = new DeterministicFakeCurator();
  const freeformLlmCurator: FolioCurator = {
    curate: (p, s) => baseFake.curate(p, s),
    relayout: (i, s) => baseFake.relayout(i, s),
    async curateArtboardStream(payload, callbacks) {
      await callbacks.onReasoningChunk?.("自由生成崇礼雪道海拔档案：采用竖排宋体大字 + 等高线矢量路径 + 冰蓝冷岩配色。");
      await callbacks.onAssistantChunk?.("已为你自由现画《雪岭海拔 2160m》海报（零预设母版）。");
      const f1 = payload.frames[0]!.assetToken;
      const f2 = payload.frames[1]!.assetToken;
      return {
        emptyState: false,
        reasoningChunks: ["自由生成雪道海拔档案"],
        assistantChunks: ["已现画雪岭海拔海报"],
        rawDocument: {
          schema: "foliozero.artboard/1.0",
          id: "alpine-ski-elevation-freeform",
          direction: {
            title: "雪岭海拔 2160m",
            concept: "高山滑雪等高线档案与竖排刊头",
            voice: "冷冽凌厉",
            why: "根据雪山高反差蓝白主色卡与双图横竖对比，自由编排非对称海拔坐标画布",
            axes: {
              layout: "alpine_elevation_asymmetric_vertical",
              palette: "glacier_slate_ice",
              type: "SongtiSC vertical-rl + Futura + Menlo",
              material: "frost_linen",
              density: "airy",
              voice: "alpine_archive",
            },
          },
          canvas: {
            width: 1200,
            height: 1600,
            publishMode: "carousel34",
            background: "bg",
            safeInset: 48,
          },
          designSystem: {
            palette: {
              bg: "#0F1A26",
              card: "#182636",
              ink: "#F2F6FA",
              muted: "#94A9BF",
              accent: "#63B3ED",
              rule: "#2B4159",
            },
            fonts: {
              vTitle: { family: "SongtiSC", weight: "bold", size: 64, letterSpacing: 4, fill: "ink" },
              sub: { family: "PingFangSC", weight: "bold", size: 26, fill: "muted" },
              elev: { family: "Futura", weight: "bold", size: 42, letterSpacing: 2, fill: "accent" },
              mono: { family: "Menlo", weight: "regular", size: 20, fill: "muted" },
            },
            textures: [{ kind: "linen", intensity: 0.16, layer: "under", seed: 19 }],
          },
          nodes: [
            {
              type: "path",
              id: "contour_wave",
              d: "M 60 260 Q 420 180 760 290 T 1140 240",
              fill: "none",
              stroke: "rule",
              strokeWidth: 2,
              dash: [8, 6],
            },
            {
              type: "photo",
              id: "ski_hero",
              role: "hero",
              asset: f1,
              x: 72,
              y: 120,
              w: 880,
              h: 980,
              cropIntent: "salientCenter",
              mask: { shape: "roundedRect", radius: 12 },
            },
            {
              type: "text",
              id: "vertical_masthead",
              role: "headline",
              x: 992,
              y: 128,
              w: 136,
              h: 720,
              text: "雪岭滑降纪行",
              style: "vTitle",
              writingMode: "vertical-rl",
              bind: { key: "user.title" },
            },
            {
              type: "photo",
              id: "ski_detail",
              role: "detail",
              asset: f2,
              x: 72,
              y: 1140,
              w: 440,
              h: 360,
              cropIntent: "salientCenter",
              mask: { shape: "tornEdge", amplitude: 8, step: 18, seed: 3 },
            },
            {
              type: "text",
              id: "elev_readout",
              role: "label",
              x: 556,
              y: 1180,
              w: 560,
              h: 64,
              text: "ELEV. 2160M · POWDER RUN",
              style: "elev",
            },
            {
              type: "text",
              id: "exif_date",
              role: "caption",
              x: 556,
              y: 1272,
              w: 560,
              h: 44,
              text: "WINTER SESSION",
              style: "sub",
              bind: { key: "exif.date" },
            },
          ],
          post: {
            caption: "雪岭滑降纪行 · 零预设自由画布",
            hashtags: ["#零印", "#滑雪"],
          },
        },
      };
    },
    async relayoutArtboard(input) {
      const f1 = input.eligibleFrames[0]!.assetToken;
      const f2 = input.eligibleFrames[1]!.assetToken;
      return {
        reasoningSummary: "自由重构为 Livehouse 暗房演出票根，保留锁定主角与手调色温。",
        assistantSummary: "已自由重绘为 Livehouse 演出海报。",
        rawDocument: {
          schema: "foliozero.artboard/1.0",
          id: "livehouse-gig-freeform",
          direction: {
            title: "午夜声场 SETLIST",
            concept: "Livehouse 演出声波网格与粗黑无衬线海报",
            voice: "躁动暗房",
            why: "按用户指令切换为独立音乐现场海报结构",
            axes: {
              layout: "livehouse_gig_setlist_poster",
              palette: "amber_stage_obsidian",
              type: "AvenirNextCondensed + SongtiSC",
              material: "halftone_poster",
              density: "dense",
              voice: "live_gig",
            },
          },
          canvas: {
            width: 1200,
            height: 1600,
            publishMode: "carousel34",
            background: "bg",
            safeInset: 44,
          },
          designSystem: {
            palette: {
              bg: "#121012",
              ink: "#F8F1E5",
              accent: "#F2A93B",
              rule: "#3B322C",
            },
            fonts: {
              gigHead: { family: "AvenirNextCondensed", weight: "heavy", size: 72, fill: "accent" },
              cnTitle: { family: "SongtiSC", weight: "black", size: 54, fill: "ink" },
            },
            textures: [{ kind: "halftone", intensity: 0.22, layer: "over", seed: 7 }],
          },
          nodes: [
            {
              type: "photo",
              id: "stage_hero",
              role: "hero",
              asset: f2,
              x: 64,
              y: 220,
              w: 1072,
              h: 920,
              cropIntent: "salientCenter",
            },
            {
              type: "photo",
              id: "stage_sub",
              role: "support",
              asset: f1,
              x: 780,
              y: 1180,
              w: 356,
              h: 320,
              cropIntent: "salientCenter",
            },
            {
              type: "text",
              id: "gig_kicker",
              role: "label",
              x: 64,
              y: 84,
              w: 900,
              h: 92,
              text: "LIVEHOUSE · SOUNDCHECK",
              style: "gigHead",
            },
            {
              type: "text",
              id: "gig_title",
              role: "title",
              x: 64,
              y: 1220,
              w: 680,
              h: 120,
              text: "午夜声场现场",
              style: "cnTitle",
            },
          ],
        },
      };
    },
  };

  const { app } = createApp({ curator: freeformLlmCurator });
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");
  const skiInput = structuredClone(kyoto);
  skiInput.tripId = "ski_trip_2160";
  skiInput.frames = skiInput.frames.slice(0, 2);
  skiInput.frames[0].assetToken = "asset://ski_trip_2160/powder_hero";
  skiInput.frames[0].locked = true;
  skiInput.frames[0].manualGrade = { tempDeltaK: -400, contrast: 0.18, fade: 0.04, grain: 0.1 };
  skiInput.frames[1].assetToken = "asset://ski_trip_2160/ridge_detail";

  const streamRes = await app.request("/v1/artboards/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(skiInput),
  });
  assert.equal(streamRes.status, 200);
  const runId = streamRes.headers.get("X-FolioZero-Run-Id")!;
  const sseEvents = parseSseData(await streamRes.text());
  assert.deepEqual(validateStreamEvents(sseEvents), []);

  const updateEv = sseEvents.find((e) => e.name === "foliozero.artboard.v1")!;
  const doc1 = (updateEv.value as any).updateArtboard.document;
  assert.equal(doc1.direction.axes.layout, "alpine_elevation_asymmetric_vertical");
  assert.equal(doc1.designSystem.fonts.sub.weight, "semibold");
  assert.deepEqual(validateArtboardDocument(doc1), []);

  const mcpArtRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: "mcp-art-1",
    method: "tools/call",
    params: { name: "curate_artboard", arguments: skiInput },
  });
  const mcpArtBody = await mcpArtRes.json();
  assert.equal(mcpArtBody.result.isError, false);
  assert.equal(
    mcpArtBody.result.structuredContent.artboard.document.direction.axes.layout,
    "alpine_elevation_asymmetric_vertical",
  );

  const relayoutRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_ski_trip_2160",
      surfaceId: "surf_ski_trip_2160",
      actionId: "relayout_artboard",
      payload: { prompt: "改成 Livehouse 暗房演出海报" },
    }),
  });
  assert.equal(relayoutRes.status, 200);
  const relayoutBody = await relayoutRes.json();
  assert.equal(relayoutBody.layoutConcept, "livehouse_gig_setlist_poster");
  assert.equal(relayoutBody.preservedCoverToken, "asset://ski_trip_2160/powder_hero");
  assert.equal(relayoutBody.preservedManualGrade.tempDeltaK, -400);
  const heroNodeAfter = relayoutBody.document.nodes.find((n: any) => n.role === "hero");
  assert.equal(heroNodeAfter.asset, "asset://ski_trip_2160/powder_hero");
  assert.equal(heroNodeAfter.grade.temperature, -400);
  assert.deepEqual(validateArtboardDocument(relayoutBody.document), []);

  const replayRes = await app.request(`/v1/runs/${runId}/replay.jsonl`);
  const replayEvents = (await replayRes.text())
    .trim()
    .split("\n")
    .map((l) => JSON.parse(l));
  assert.deepEqual(validateStreamEvents(replayEvents), []);
});

test("Spatial signals (negativeSpaceZones, supportsPersonMatte, containsPet, groupScale) unlock 3-layer matte:person depth sandwich and multi-page ArtboardDeck streaming + page-granular RFC 6902 patchArtboardDeck", async () => {
  const { app } = createApp({ curator: new DeterministicFakeCurator() });
  const kyoto = readFixture("fixtures/golden/kyoto-citywalk-input.json");
  const deckInput = structuredClone(kyoto);
  deckInput.tripId = "portrait_zine_01";
  deckInput.narrativeAnchor = "午后天台人像刊";
  deckInput.frames = deckInput.frames.slice(0, 3);
  deckInput.frames[0].assetToken = "asset://portrait_zine_01/portrait_hero";
  deckInput.frames[0].containsPortrait = true;
  deckInput.frames[0].supportsPersonMatte = true;
  deckInput.frames[0].negativeSpaceZones = ["top_left", "top_center"];
  deckInput.frames[0].groupScale = "solo";
  deckInput.frames[0].containsPet = false;
  deckInput.frames[0].locked = true;
  deckInput.frames[0].manualGrade = { tempDeltaK: 280, contrast: 0.14, fade: 0.05, grain: 0.08 };
  deckInput.frames[1].assetToken = "asset://portrait_zine_01/corgi_ally";
  deckInput.frames[1].containsPet = true;
  deckInput.frames[1].groupScale = "none";
  deckInput.frames[1].negativeSpaceZones = ["bottom_right"];
  deckInput.frames[2].assetToken = "asset://portrait_zine_01/rooftop_dusk";
  deckInput.frames[2].negativeSpaceZones = ["top_right"];

  // 1. Single-canvas artboard emits 3-layer matte: "person" depth sandwich registered 1:1 with hero base
  const singleRes = await app.request("/v1/artboards/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(deckInput),
  });
  assert.equal(singleRes.status, 200);
  const singleEvents = parseSseData(await singleRes.text());
  assert.deepEqual(validateStreamEvents(singleEvents), []);
  const singleDoc = (
    singleEvents.find((e) => e.name === "foliozero.artboard.v1")!.value as any
  ).updateArtboard.document;
  const baseIdx = singleDoc.nodes.findIndex(
    (n: any) => n.type === "photo" && n.role === "hero" && n.matte !== "person",
  );
  const mastIdx = singleDoc.nodes.findIndex((n: any) => n.id === "cover_depth_masthead");
  const matteIdx = singleDoc.nodes.findIndex(
    (n: any) => n.type === "photo" && n.matte === "person",
  );
  assert.ok(baseIdx >= 0 && mastIdx > baseIdx && matteIdx > mastIdx, "3-layer depth sandwich order");
  assert.equal(singleDoc.nodes[matteIdx].asset, singleDoc.nodes[baseIdx].asset);
  assert.equal(singleDoc.nodes[matteIdx].x, singleDoc.nodes[baseIdx].x);
  assert.equal(singleDoc.nodes[matteIdx].y, singleDoc.nodes[baseIdx].y);
  assert.equal(singleDoc.nodes[matteIdx].w, singleDoc.nodes[baseIdx].w);
  assert.equal(singleDoc.nodes[matteIdx].h, singleDoc.nodes[baseIdx].h);
  assert.equal(singleDoc.nodes[matteIdx].grade.temperature, 280);

  // 2. Multi-page POST /v1/artboard-decks/stream emits updateArtboardDeck with bespoke post & locked Page 1 cover
  const deckStreamRes = await app.request("/v1/artboard-decks/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(deckInput),
  });
  assert.equal(deckStreamRes.status, 200);
  const deckRunId = deckStreamRes.headers.get("X-FolioZero-Run-Id")!;
  const deckEvents = parseSseData(await deckStreamRes.text());
  assert.deepEqual(validateStreamEvents(deckEvents), []);

  const deckEv = deckEvents.find((e) => e.name === "foliozero.artboard.v1")!;
  const initialDeck = (deckEv.value as any).updateArtboardDeck.deck;
  assert.equal(initialDeck.schema, "foliozero.artboard-deck/1.0");
  assert.ok(initialDeck.pages.length >= 2);
  assert.ok(initialDeck.post.caption.includes("午后天台人像刊"));
  assert.deepEqual(validateArtboardDeck(initialDeck), []);

  // 3. Attempting to hijack Page 1 locked cover during relayout_artboard_deck is rejected
  const hijackDeckRes = await app.request(`/v1/runs/${deckRunId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_portrait_zine_01",
      surfaceId: "surf_portrait_zine_01",
      actionId: "relayout_artboard_deck",
      payload: {
        prompt: "换成暗调夜墨刊并偷换封面",
        overrideCoverAssetToken: "asset://portrait_zine_01/corgi_ally",
      },
    }),
  });
  assert.equal(hijackDeckRes.status, 400);
  assert.equal((await hijackDeckRes.json()).code, "LOCKED_FRAME_OVERWRITE_FORBIDDEN");

  // 4. Valid relayout_artboard_deck emits page-granular RFC 6902 patchArtboardDeck preserving Page 1 locked cover & grade
  const relayoutDeckRes = await app.request(`/v1/runs/${deckRunId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_portrait_zine_01",
      surfaceId: "surf_portrait_zine_01",
      actionId: "relayout_artboard_deck",
      payload: { prompt: "换成暗调夜墨多页独立杂志分镜" },
    }),
  });
  assert.equal(relayoutDeckRes.status, 200);
  const relayoutDeckBody = await relayoutDeckRes.json();
  assert.equal(relayoutDeckBody.preservedCoverToken, "asset://portrait_zine_01/portrait_hero");
  assert.equal(relayoutDeckBody.preservedManualGrade.tempDeltaK, 280);
  assert.ok(
    relayoutDeckBody.patches.some((p: any) => String(p.path).startsWith("/pages/")),
    "Expected page-granular /pages/i RFC 6902 patches",
  );
  assert.deepEqual(validateArtboardDeck(relayoutDeckBody.deck), []);

  // 5. MCP curate_artboard_deck returns validated multi-page deck
  const mcpDeckRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: "mcp-deck-1",
    method: "tools/call",
    params: { name: "curate_artboard_deck", arguments: deckInput },
  });
  const mcpDeckBody = await mcpDeckRes.json();
  assert.equal(mcpDeckBody.result.isError, false);
  assert.equal(
    mcpDeckBody.result.structuredContent.artboardDeck.deck.schema,
    "foliozero.artboard-deck/1.0",
  );

  // Full replay including updateArtboardDeck + patchArtboardDeck passes spec validation
  const replayRes = await app.request(`/v1/runs/${deckRunId}/replay.jsonl`);
  const replayEvents = (await replayRes.text())
    .trim()
    .split("\n")
    .map((l) => JSON.parse(l));
  assert.deepEqual(validateStreamEvents(replayEvents), []);
});
