#!/usr/bin/env node
/**
 * RollMorph Zero-Dependency Spec, Privacy Firewall & Cross-Platform Registry Gate
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { rankItems } from "./scoring-engine.mjs";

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
const scoringSchema = readJson("spec/scoring-expression.schema.json");
const privacySchema = readJson("spec/privacy-payload.schema.json");

const ALLOWED_AG_UI_TYPES = new Set(agUiSchema.properties.type.enum);
const ALLOWED_CUSTOM_NAMES = new Set(agUiSchema.properties.name.enum);
const HOST_CHROME_SET = new Set(a2uiCatalog.hostChromeExcludedFromCatalog.map((x) => x.name));
const CATALOG_COMPONENTS = {
  ...a2uiCatalog.primitives,
  ...a2uiCatalog.domainComponents,
};
const ALLOWED_ASSET_TOKEN = /^asset:\/\/[a-z0-9_-]+\/[a-z0-9_-]+$/;
const FORBIDDEN_VALUE_PATTERNS = [/data:image\//i, /;base64,/i, /^\/9j\//, /^iVBORw0KGgo/];
const ALLOWED_ITEM_KEYS = new Set(["assetToken", "label", "attributes", "riskNotes"]);
const ALLOWED_PAYLOAD_KEYS = new Set(["batchId", "modeHint", "userConfirmedRedaction", "userGoal", "items"]);

export function validatePrivacyPayload(payload) {
  const errors = [];
  if (!payload || typeof payload !== "object") {
    return ["INVALID_PAYLOAD_OBJECT"];
  }
  for (const key of Object.keys(payload)) {
    if (!ALLOWED_PAYLOAD_KEYS.has(key)) errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:${key}`);
  }
  if (payload.userConfirmedRedaction !== true) {
    errors.push("REDACTION_NOT_CONFIRMED");
  }
  if (!Array.isArray(payload.items) || payload.items.length < 2 || payload.items.length > 40) {
    errors.push("INVALID_ITEMS_COUNT");
    return errors;
  }
  for (const item of payload.items) {
    for (const k of Object.keys(item)) {
      if (!ALLOWED_ITEM_KEYS.has(k)) errors.push(`UNKNOWN_OR_FORBIDDEN_KEY:${k}`);
    }
    if (typeof item.assetToken !== "string" || !ALLOWED_ASSET_TOKEN.test(item.assetToken)) {
      errors.push(`INVALID_ASSET_TOKEN:${item.assetToken}`);
    }
    const serialized = JSON.stringify(item);
    for (const re of FORBIDDEN_VALUE_PATTERNS) {
      if (re.test(serialized)) {
        errors.push("FORBIDDEN_IMAGE_OR_RAW_CONTENT");
        break;
      }
    }
  }
  return errors;
}

export function validateStreamEvents(events) {
  const errors = [];
  let prevSeq = 0;
  const surfaces = new Map();

  for (const ev of events) {
    if (!ALLOWED_AG_UI_TYPES.has(ev.type)) {
      errors.push(`UNKNOWN_AG_UI_EVENT:${ev.type}`);
    }
    if (!Number.isInteger(ev.seq) || ev.seq <= prevSeq) {
      errors.push(`NON_MONOTONIC_SEQ:${ev.seq}<=${prevSeq}`);
    }
    prevSeq = ev.seq;

    if (ev.type === "CUSTOM") {
      if (!ALLOWED_CUSTOM_NAMES.has(ev.name)) {
        errors.push(`UNKNOWN_CUSTOM_NAMESPACE:${ev.name}`);
        continue;
      }
      if (ev.name === "rollmorph.a2ui.v1") {
        const msg = ev.value || {};
        const keys = Object.keys(msg);
        if (keys.length !== 1) {
          errors.push("A2UI_ENVELOPE_MUST_HAVE_SINGLE_KEY");
          continue;
        }
        const kind = keys[0];
        if (kind === "surfaceUpdate") {
          const { surfaceId, components } = msg.surfaceUpdate;
          const map = surfaces.get(surfaceId) ?? new Map();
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
            map.set(node.id, { compName, props });
          }
          surfaces.set(surfaceId, map);
        } else if (kind === "beginRendering") {
          const { surfaceId, root, catalogId } = msg.beginRendering;
          if (catalogId !== a2uiCatalog.catalogId) {
            errors.push(`CATALOG_ID_MISMATCH:${catalogId}`);
          }
          const map = surfaces.get(surfaceId);
          if (!map || !map.has(root)) {
            errors.push(`MISSING_ROOT_COMPONENT:${surfaceId}.${root}`);
          } else {
            // Check no dangling child references in Stack nodes
            for (const [id, entry] of map.entries()) {
              if (entry.compName === "Stack") {
                for (const cid of entry.props.children || []) {
                  if (!map.has(cid)) {
                    errors.push(`DANGLING_CHILD_REF:${id}->${cid}`);
                  }
                }
              }
            }
          }
        } else if (kind === "dataModelUpdate") {
          const { path: ptr, value } = msg.dataModelUpdate;
          if (typeof ptr !== "string" || !ptr.startsWith("/")) {
            errors.push(`INVALID_JSON_POINTER:${ptr}`);
          }
          if (ptr === "/items" && Array.isArray(value)) {
            for (const it of value) {
              if (!ALLOWED_ASSET_TOKEN.test(it.assetToken || "")) {
                errors.push(`INVALID_ASSET_TOKEN:${it.assetToken}`);
              }
            }
          }
        }
      }
    }
  }

  return errors;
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
      "a2uiPrimitives",
      Object.keys(catalog.primitives),
      extractSwiftStringCollection(swiftSource, "a2uiPrimitives"),
    ),
    ...diffRegistrySets(
      "iOS CatalogRegistry",
      "a2uiDomainComponents",
      Object.keys(catalog.domainComponents),
      extractSwiftStringCollection(swiftSource, "a2uiDomainComponents"),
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

  // 1. Verify catalog disjointness between Host Chrome and Model Catalog
  for (const hc of HOST_CHROME_SET) {
    if (CATALOG_COMPONENTS[hc]) {
      failures.push(`Host chrome component leaked into model catalog: ${hc}`);
    }
  }
  console.log(`[OK] Spec loaded: ${Object.keys(a2uiCatalog.primitives).length} primitives + ${Object.keys(a2uiCatalog.domainComponents).length} domain components, ${HOST_CHROME_SET.size} host-chrome excluded.`);

  // 2. Validate golden outbound privacy payloads
  for (const file of [
    "fixtures/golden/compare-hotels-input.json",
    "fixtures/golden/cull-burst-input.json",
  ]) {
    const payload = readJson(file);
    const errs = validatePrivacyPayload(payload);
    if (errs.length) failures.push(`${file}: ${errs.join(", ")}`);
    else console.log(`[OK] Privacy payload verified (0 raw bytes): ${file}`);
  }

  // 3. Validate golden AG-UI + A2UI JSONL sessions & verify scoring consistency
  for (const file of [
    "fixtures/golden/compare-hotels-session.jsonl",
    "fixtures/golden/cull-burst-photos-session.jsonl",
  ]) {
    const lines = fs.readFileSync(path.join(ROOT, file), "utf8").trim().split("\n");
    const events = lines.map((l) => JSON.parse(l));
    const errs = validateStreamEvents(events);
    if (errs.length) {
      failures.push(`${file}: ${errs.join(", ")}`);
      continue;
    }
    // Extract /scoring, /weights, /items to verify on-device ranker runs cleanly
    let scoring = null;
    let weights = null;
    let items = null;
    for (const ev of events) {
      const dm = ev?.value?.dataModelUpdate;
      if (!dm) continue;
      if (dm.path === "/scoring") scoring = dm.value;
      if (dm.path === "/weights") weights = dm.value;
      if (dm.path === "/items") items = dm.value;
    }
    const ranked = rankItems(items, scoring, weights);
    console.log(`[OK] Golden session verified: ${file} (${events.length} events, top1=${ranked[0].label} @ ${ranked[0].score})`);
  }

  // 4. Verify every chaos / security violation is caught deterministically
  const chaos = readJson("fixtures/chaos/malformed-and-privacy-violations.json");
  for (const c of chaos.privacyViolations) {
    const errs = validatePrivacyPayload(c.payload);
    if (!errs.some((e) => e.startsWith(c.expectedError))) {
      failures.push(`Chaos privacy case '${c.name}' missed expected '${c.expectedError}', got: ${errs.join(", ")}`);
    } else {
      console.log(`[OK] Chaos blocked: ${c.name} -> ${c.expectedError}`);
    }
  }
  for (const c of chaos.streamViolations) {
    const errs = validateStreamEvents(c.events);
    if (!errs.some((e) => e.startsWith(c.expectedError))) {
      failures.push(`Chaos stream case '${c.name}' missed expected '${c.expectedError}', got: ${errs.join(", ")}`);
    } else {
      console.log(`[OK] Chaos blocked: ${c.name} -> ${c.expectedError}`);
    }
  }

  // 5. Ensure scoring & privacy schemas are syntactically valid JSON Schema drafts
  if (!scoringSchema.required.includes("formula") || !privacySchema.required.includes("userConfirmedRedaction")) {
    failures.push("Core schema invariants missing");
  }

  // 6. Cross-layer registry diff check: apps/server/src/catalog.ts vs spec/a2ui-catalog.v1.json
  const serverCatalogPath = path.join(ROOT, "apps/server/src/catalog.ts");
  if (fs.existsSync(serverCatalogPath)) {
    const src = stripCodeComments(fs.readFileSync(serverCatalogPath, "utf8"));
    const extractArray = (constName) => {
      const m = src.match(new RegExp(`export const ${constName}\\s*=\\s*\\[([\\s\\S]*?)\\]`));
      if (!m) return null;
      return [...m[1].matchAll(/"([^"]+)"/g)].map((x) => x[1]);
    };
    const serverDiffs = [
      ...diffRegistrySets("Server", "A2UI_PRIMITIVES", Object.keys(a2uiCatalog.primitives), extractArray("A2UI_PRIMITIVES")),
      ...diffRegistrySets("Server", "A2UI_DOMAIN_COMPONENTS", Object.keys(a2uiCatalog.domainComponents), extractArray("A2UI_DOMAIN_COMPONENTS")),
      ...diffRegistrySets("Server", "HOST_CHROME_EXCLUDED", Array.from(HOST_CHROME_SET), extractArray("HOST_CHROME_EXCLUDED")),
    ];
    if (serverDiffs.length > 0) {
      failures.push(...serverDiffs);
    } else {
      console.log("[OK] Cross-layer registry diff clean: spec/a2ui-catalog.v1.json <-> apps/server/src/catalog.ts");
    }
  }

  // 7. Cross-layer registry diff check: apps/ios/RollMorphKit/Sources/RollMorphKit/CatalogRegistry.swift vs spec/a2ui-catalog.v1.json
  const iosCatalogRelPath = "apps/ios/RollMorphKit/Sources/RollMorphKit/CatalogRegistry.swift";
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
    console.log(`[INFO] iOS registry pending integration (${iosCatalogRelPath} not found yet; auto-enforcement enabled once present).`);
  }

  if (failures.length > 0) {
    console.error("\n[FAILED] Spec validation errors:");
    for (const f of failures) console.error(" -", f);
    process.exit(1);
  }
  console.log("\nALL_SPEC_AND_CHAOS_CHECKS_PASSED");
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
