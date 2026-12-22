import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createApp } from "../src/app.js";
import { DeterministicFakeAnalyzer, OpenAICompatibleAnalyzer } from "../src/provider.js";
import { validateStreamEvents } from "../../../scripts/checks/validate-spec.mjs";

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

test("GET /health & /v1/catalog return contract metadata", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const health = await app.request("/health");
  assert.equal(health.status, 200);
  const hJson = await health.json();
  assert.equal(hJson.ok, true);
  assert.equal(hJson.rawImageUploadAllowed, false);

  const catalog = await app.request("/v1/catalog");
  assert.equal(catalog.status, 200);
  const cJson = await catalog.json();
  assert.equal(cJson.catalogId, "rollmorph.catalog.v1");
});

test("POST /v1/runs/stream emits spec-valid AG-UI + A2UI 1.0 stream for compare scenario and exports replay.jsonl", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const input = readFixture("fixtures/golden/compare-hotels-input.json");

  const res = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });

  assert.equal(res.status, 200);
  assert.equal(res.headers.get("X-RollMorph-Raw-Image-Bytes"), "0");
  const runId = res.headers.get("X-RollMorph-Run-Id");
  assert.ok(runId && runId.startsWith("run_"));

  const events = parseSseData(await res.text());
  assert.ok(events.length >= 10);
  assert.equal(events[0].type, "RUN_STARTED");
  assert.equal(events.at(-1)?.type, "RUN_FINISHED");

  // Validate recorded stream against Day 1 spec gate
  const specErrors = validateStreamEvents(events);
  assert.deepEqual(specErrors, []);

  // Verify JSONL replay export matches
  const replayRes = await app.request(`/v1/runs/${runId}/replay.jsonl`);
  assert.equal(replayRes.status, 200);
  const replayLines = (await replayRes.text()).trim().split("\n");
  assert.equal(replayLines.length, events.length);
});

test("POST /v1/runs/stream reuses same A2UI catalog for burst photo culling scenario", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const input = readFixture("fixtures/golden/cull-burst-input.json");

  const res = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });

  assert.equal(res.status, 200);
  const events = parseSseData(await res.text());
  const specErrors = validateStreamEvents(events);
  assert.deepEqual(specErrors, []);

  const surfaceEvent = events.find(
    (e) => e.type === "CUSTOM" && e.name === "rollmorph.a2ui.v1" && "surfaceUpdate" in (e.value as object),
  );
  assert.ok(surfaceEvent);
  const serialized = JSON.stringify(surfaceEvent);
  assert.ok(serialized.includes("LocalAssetGrid"));
  assert.ok(serialized.includes("WeightSliderGroup"));
  assert.ok(serialized.includes("RankedSwipeList"));
});

test("Privacy firewall rejects all 4 chaos privacy violations with HTTP 400", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const chaos = readFixture("fixtures/chaos/malformed-and-privacy-violations.json");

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

test("Upstream POST /v1/runs/:runId/actions handles eliminate/restore, stop adjudication, and forbids sendDataModel", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const input = readFixture("fixtures/golden/compare-hotels-input.json");

  const streamRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });
  const runId = streamRes.headers.get("X-RollMorph-Run-Id")!;
  await streamRes.text();

  // 1. Forbid full sendDataModel round-trip
  const badRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "eliminate_item",
      sendDataModel: { items: [] },
    }),
  });
  assert.equal(badRes.status, 400);
  assert.equal((await badRes.json()).code, "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN");

  // 2. Eliminate then restore item
  const elimRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "eliminate_item",
      payload: { itemId: "opt_c" },
    }),
  });
  assert.equal(elimRes.status, 200);
  assert.deepEqual((await elimRes.json()).eliminatedIds, ["opt_c"]);

  const restoreRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "restore_item",
      payload: { itemId: "opt_c" },
    }),
  });
  assert.equal(restoreRes.status, 200);
  assert.deepEqual((await restoreRes.json()).eliminatedIds, []);

  // 3. Server-side stop adjudication: already finished run remains finished
  const stopRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "stop_run",
    }),
  });
  assert.equal(stopRes.status, 200);
  assert.equal((await stopRes.json()).status, "finished");
});

test("BYOK OpenAI-compatible provider fails loudly when config is incomplete (no silent fallback)", () => {
  assert.throws(
    () => new OpenAICompatibleAnalyzer({ mode: "openai-compatible", baseUrl: "https://api.example.com/v1" }),
    /BYOK_CONFIG_INCOMPLETE/,
  );
});

async function postMcp(
  app: ReturnType<typeof createApp>["app"],
  body: unknown,
) {
  return app.request("/mcp", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

test("POST /mcp supports MCP initialize, notifications/initialized, ping, and tools/list", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });

  // GET /mcp returns 405 per Streamable HTTP minimal subset
  const getRes = await app.request("/mcp", { method: "GET" });
  assert.equal(getRes.status, 405);
  assert.equal(getRes.headers.get("Allow"), "POST");

  // initialize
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
  assert.equal(initRes.headers.get("X-RollMorph-Raw-Image-Bytes"), "0");
  const initBody = await initRes.json();
  assert.equal(initBody.jsonrpc, "2.0");
  assert.equal(initBody.id, 1);
  assert.equal(initBody.result.protocolVersion, "2025-03-26");
  assert.equal(initBody.result.serverInfo.name, "rollmorph-server");

  // notifications/initialized returns 202 Accepted with empty body
  const notifRes = await postMcp(app, {
    jsonrpc: "2.0",
    method: "notifications/initialized",
  });
  assert.equal(notifRes.status, 202);

  // ping
  const pingRes = await postMcp(app, { jsonrpc: "2.0", id: "ping-1", method: "ping" });
  assert.equal(pingRes.status, 200);
  assert.deepEqual((await pingRes.json()).result, {});

  // tools/list
  const listRes = await postMcp(app, { jsonrpc: "2.0", id: 2, method: "tools/list" });
  assert.equal(listRes.status, 200);
  const listBody = await listRes.json();
  const toolNames = listBody.result.tools.map((t: { name: string }) => t.name);
  assert.deepEqual(toolNames, ["compare_options", "inspect_privacy_payload"]);
});

test("POST /mcp tools/call compare_options ranks options deterministically and honors weightsOverride", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const hotelsInput = readFixture("fixtures/golden/compare-hotels-input.json");

  const defaultRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 10,
    method: "tools/call",
    params: {
      name: "compare_options",
      arguments: hotelsInput,
    },
  });
  assert.equal(defaultRes.status, 200);
  assert.equal(defaultRes.headers.get("X-RollMorph-Raw-Image-Bytes"), "0");
  const defaultBody = await defaultRes.json();
  assert.equal(defaultBody.result.isError, false);
  const structured = defaultBody.result.structuredContent;
  assert.equal(structured.ok, true);
  assert.equal(structured.mode, "compare_screenshots");
  assert.equal(structured.privacyAudit.rawImageBytes, 0);
  assert.equal(structured.ranking.length, 4);
  assert.equal(structured.ranking[0].rank, 1);
  assert.ok(structured.riskSummary.length >= 2);

  // Overriding price weight to 1.0 deterministically flips winner to cheapest hotel (opt_b)
  const priceOnlyRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 11,
    method: "tools/call",
    params: {
      name: "compare_options",
      arguments: {
        ...hotelsInput,
        weightsOverride: {
          price_cny: 1,
          distance_km: 0,
          rating: 0,
          quiet_score: 0,
        },
      },
    },
  });
  assert.equal(priceOnlyRes.status, 200);
  const priceBody = await priceOnlyRes.json();
  assert.equal(priceBody.result.isError, false);
  assert.equal(priceBody.result.structuredContent.topChoice.id, "opt_b");
  assert.equal(priceBody.result.structuredContent.ranking[0].score, 100);

  // Burst photo culling scenario works through the exact same MCP tool
  const cullInput = readFixture("fixtures/golden/cull-burst-input.json");
  const cullRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 12,
    method: "tools/call",
    params: {
      name: "compare_options",
      arguments: cullInput,
    },
  });
  assert.equal(cullRes.status, 200);
  const cullBody = await cullRes.json();
  assert.equal(cullBody.result.isError, false);
  assert.equal(cullBody.result.structuredContent.mode, "cull_burst_photos");
  assert.deepEqual(cullBody.result.structuredContent.suggestedEliminateIds, ["shot_2"]);
});

test("POST /mcp compare_options rejects all chaos privacy violations and base64 smuggling", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const chaos = readFixture("fixtures/chaos/malformed-and-privacy-violations.json");

  for (const [idx, item] of chaos.privacyViolations.entries()) {
    const res = await postMcp(app, {
      jsonrpc: "2.0",
      id: `chaos-${idx}`,
      method: "tools/call",
      params: {
        name: "compare_options",
        arguments: item.payload,
      },
    });
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.result.isError, true, `Expected isError=true for ${item.name}`);
    assert.equal(
      body.result.structuredContent.code,
      item.expectedError,
      `Expected ${item.expectedError} for ${item.name}`,
    );
    assert.equal(body.result.structuredContent.rawImageBytes, 0);
  }

  // Reject base64 image smuggled inside weightsOverride
  const hotelsInput = readFixture("fixtures/golden/compare-hotels-input.json");
  const smuggleRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: "smuggle-1",
    method: "tools/call",
    params: {
      name: "compare_options",
      arguments: {
        ...hotelsInput,
        weightsOverride: { leak: "data:image/jpeg;base64,/9j/4AAQSkZJRg==" },
      },
    },
  });
  assert.equal(smuggleRes.status, 200);
  const smuggleBody = await smuggleRes.json();
  assert.equal(smuggleBody.result.isError, true);
  assert.equal(smuggleBody.result.structuredContent.code, "FORBIDDEN_IMAGE_OR_RAW_CONTENT");
});

test("POST /mcp inspect_privacy_payload audits valid and invalid payloads with byte counts and block reasons", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const hotelsInput = readFixture("fixtures/golden/compare-hotels-input.json");

  const passRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 20,
    method: "tools/call",
    params: {
      name: "inspect_privacy_payload",
      arguments: { payload: hotelsInput },
    },
  });
  assert.equal(passRes.status, 200);
  const passBody = await passRes.json();
  assert.equal(passBody.result.isError, false);
  assert.equal(passBody.result.structuredContent.passed, true);
  assert.equal(passBody.result.structuredContent.rawImageBytes, 0);
  assert.ok(passBody.result.structuredContent.payloadBytes > 100);
  assert.equal(passBody.result.structuredContent.itemCount, 4);

  const chaos = readFixture("fixtures/chaos/malformed-and-privacy-violations.json");
  for (const [idx, item] of chaos.privacyViolations.entries()) {
    const failRes = await postMcp(app, {
      jsonrpc: "2.0",
      id: `audit-${idx}`,
      method: "tools/call",
      params: {
        name: "inspect_privacy_payload",
        arguments: { payload: item.payload },
      },
    });
    assert.equal(failRes.status, 200);
    const failBody = await failRes.json();
    assert.equal(failBody.result.isError, false);
    assert.equal(failBody.result.structuredContent.passed, false);
    assert.equal(failBody.result.structuredContent.code, item.expectedError);
    assert.ok(typeof failBody.result.structuredContent.blockedReason === "string");
    assert.ok(failBody.result.structuredContent.payloadBytes > 0);
  }
});

test("POST /mcp returns standard JSON-RPC 2.0 errors for malformed requests and unknown methods/tools", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });

  const parseErrRes = await postMcp(app, "{broken json");
  assert.equal(parseErrRes.status, 400);
  assert.equal((await parseErrRes.json()).error.code, -32700);

  const invalidReqRes = await postMcp(app, { jsonrpc: "1.0", id: 1, method: "ping" });
  assert.equal(invalidReqRes.status, 400);
  assert.equal((await invalidReqRes.json()).error.code, -32600);

  const unknownMethodRes = await postMcp(app, { jsonrpc: "2.0", id: 2, method: "resources/list" });
  assert.equal(unknownMethodRes.status, 200);
  assert.equal((await unknownMethodRes.json()).error.code, -32601);

  const unknownToolRes = await postMcp(app, {
    jsonrpc: "2.0",
    id: 3,
    method: "tools/call",
    params: { name: "delete_all_photos", arguments: {} },
  });
  assert.equal(unknownToolRes.status, 200);
  assert.equal((await unknownToolRes.json()).error.code, -32602);
});
