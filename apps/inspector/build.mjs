#!/usr/bin/env node
/**
 * FolioZero Inspector Static Data, Grading Engine & Sample Photo Synchronizer
 * Bundles spec/, fixtures/, scripts/checks/grading-engine.mjs, and sample photos
 * into zero-dependency static assets so apps/inspector/ can be deployed directly to
 * GitHub Pages with zero backend and zero external CDNs.
 *
 * Usage:
 *   node apps/inspector/build.mjs          # sync generated files & sample photos
 *   node apps/inspector/build.mjs --check  # verify zero drift (for CI / pnpm run verify)
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");

function readJson(relPath) {
  return JSON.parse(fs.readFileSync(path.join(REPO_ROOT, relPath), "utf8"));
}

function readJsonl(relPath) {
  return fs
    .readFileSync(path.join(REPO_ROOT, relPath), "utf8")
    .trim()
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line));
}

export const SAMPLE_FILES = Object.freeze([
  "kyoto-alley-hero.jpg",
  "museum-concrete-sky.jpg",
  "cafe-travertine-sun.jpg",
  "lantern-rain-night.jpg",
  "scene-pet-park.jpg",
  "scene-checkin-portrait.jpg",
]);

const SAMPLE_SOURCE_DIRS = Object.freeze([
  "assets/samples",
  "apps/ios/FolioZeroKit/Sources/FolioZeroKit/Resources/Artboards",
]);

export const ASSET_SAMPLE_MAP = Object.freeze({
  "asset://kyoto_citywalk_01/kyoto_alley_hero": {
    src: "./samples/kyoto-alley-hero.jpg",
    filename: "kyoto-alley-hero.jpg",
    title: "清晨湿润石板巷",
    enTitle: "Morning Stone Alley",
    cameraMeta: "35mm · f/2.8 · ISO 200 · 5600K",
  },
  "asset://kyoto_citywalk_01/museum_concrete_sky": {
    src: "./samples/museum-concrete-sky.jpg",
    filename: "museum-concrete-sky.jpg",
    title: "午间清水混凝土庭院",
    enTitle: "Concrete Courtyard",
    cameraMeta: "35mm · f/5.6 · ISO 100 · 5400K",
  },
  "asset://kyoto_citywalk_01/cafe_travertine_sun": {
    src: "./samples/cafe-travertine-sun.jpg",
    filename: "cafe-travertine-sun.jpg",
    title: "午后斜阳洞石咖啡馆",
    enTitle: "Afternoon Window Cafe",
    cameraMeta: "50mm · f/2.0 · ISO 160 · 4600K",
  },
  "asset://kyoto_citywalk_01/lantern_rain_night": {
    src: "./samples/lantern-rain-night.jpg",
    filename: "lantern-rain-night.jpg",
    title: "雨夜灯笼巷",
    enTitle: "Rainy Lantern Lane",
    cameraMeta: "35mm · f/1.4 · ISO 1600 · 3100K",
  },
});

const CHAOS_META = Object.freeze({
  reject_base64_image_smuggling: {
    category: "privacy",
    title: "原图 Base64 偷渡外发",
    subtitle: "语义标签中夹带 data:image/jpeg;base64 二进制片段，零原图防火墙立即阻断",
    shortLabel: "原图偷渡",
  },
  reject_raw_gps_coordinates: {
    category: "privacy",
    title: "原始 GPS 经纬度泄露",
    subtitle: "企图外发 gps.latitude / longitude 精确坐标（仅允许相对站点标签）",
    shortLabel: "GPS 经纬度",
  },
  reject_non_opaque_asset_token: {
    category: "privacy",
    title: "泄露本地相册文件路径",
    subtitle: "assetToken 为 file:///var/mobile/Media/DCIM/... 而非不透明 asset:// 句柄",
    shortLabel: "本地路径泄露",
  },
  reject_unconfirmed_privacy_audit: {
    category: "privacy",
    title: "跳过隐私审计确认",
    subtitle: "userConfirmedAudit 为 false，未经宿主 PrivacyAuditSheet 显式放行",
    shortLabel: "未确认审计",
  },
  reject_pii_phone_in_ambient_keywords: {
    category: "privacy",
    title: "环境词夹带手机号 PII",
    subtitle: "ambientKeywords 出现未脱敏手机号（13800138000），零 PII 防火墙立即阻断",
    shortLabel: "环境词 PII",
  },
  reject_raw_gps_in_narrative_anchor: {
    category: "privacy",
    title: "叙事锚点夹带原始 GPS",
    subtitle: "narrativeAnchor 混入精确经纬度（35.0037, 135.7785），零 GPS 防火墙立即阻断",
    shortLabel: "锚点 GPS 泄露",
  },
  reject_host_chrome_hijack: {
    category: "stream",
    title: "劫持宿主暗房控件",
    subtitle: "模型企图在 updateComponents 中输出宿主专属 DarkroomGradingDeck",
    shortLabel: "Host Chrome 劫持",
  },
  reject_unknown_a2ui_component: {
    category: "stream",
    title: "注入未知 WebView 脚本",
    subtitle: "模型输出未在 foliozero.editorial.v1 注册的 ArbitraryHtmlWebView",
    shortLabel: "未知组件注入",
  },
  reject_seq_gap_missing_frame_2: {
    category: "stream",
    title: "删第 2 帧跳号（seq 1 → 3）",
    subtitle: "AG-UI 事件流缺失 seq=2，连续性门禁触发 SEQ_GAP_DETECTED 降级",
    shortLabel: "删第 2 帧跳号",
  },
  reject_create_surface_missing_root: {
    category: "stream",
    title: "缺失显式 rootComponentId",
    subtitle: "createSurface 未声明显式根节点 ID，无法安全构建杂志组件树",
    shortLabel: "缺失 Root 节点",
  },
  reject_full_send_data_model_in_create_surface: {
    category: "stream",
    title: "企图开启全量 sendDataModel",
    subtitle: "createSurface 携带 sendDataModel: true，违反零全量回传约束",
    shortLabel: "禁止全量回传",
  },
  reject_overwrite_locked_cover: {
    category: "stream",
    title: "越权覆盖已锁定封面",
    subtitle: "用户在 STATE_SNAPSHOT 已锁定封面主图，模型企图替换封面并解锁",
    shortLabel: "越权改锁图",
  },
  reject_upstream_send_data_model_action: {
    category: "action",
    title: "上行动作夹带全量 dataModel",
    subtitle: "上行 userAction 企图附带 sendDataModel 对象，被精简上行门禁阻断",
    shortLabel: "上行全量回传",
  },
});

export function buildGeneratedOutputs() {
  const catalogSpec = readJson("spec/a2ui-catalog.v1.json");
  const agUiSchema = readJson("spec/ag-ui-events.schema.json");
  const privacySchema = readJson("spec/privacy-payload.schema.json");
  const gradingSchema = readJson("spec/grading-math.schema.json");
  const artboardSchema = readJson("spec/artboard.v1.schema.json");

  const kyotoInput = readJson("fixtures/golden/kyoto-citywalk-input.json");
  const kyotoSession = readJsonl("fixtures/golden/kyoto-citywalk-session.jsonl");
  const kyotoRelayout = readJsonl("fixtures/golden/kyoto-relayout-patch.jsonl");
  const chaos = readJson("fixtures/chaos/violations.json");

  const chaosCases = [
    ...(chaos.privacyViolations ?? []).map((c) => ({
      id: c.name,
      category: "privacy",
      expectedError: c.expectedError,
      title: CHAOS_META[c.name]?.title ?? c.name,
      subtitle: CHAOS_META[c.name]?.subtitle ?? c.expectedError,
      shortLabel: CHAOS_META[c.name]?.shortLabel ?? c.name,
      payload: c.payload,
    })),
    ...(chaos.streamViolations ?? []).map((c) => ({
      id: c.name,
      category: "stream",
      expectedError: c.expectedError,
      title: CHAOS_META[c.name]?.title ?? c.name,
      subtitle: CHAOS_META[c.name]?.subtitle ?? c.expectedError,
      shortLabel: CHAOS_META[c.name]?.shortLabel ?? c.name,
      events: c.events,
    })),
    ...(chaos.actionViolations ?? []).map((c) => ({
      id: c.name,
      category: "action",
      expectedError: c.expectedError,
      title: CHAOS_META[c.name]?.title ?? c.name,
      subtitle: CHAOS_META[c.name]?.subtitle ?? c.expectedError,
      shortLabel: CHAOS_META[c.name]?.shortLabel ?? c.name,
      action: c.action,
    })),
  ];

  const privacyCount = chaosCases.filter((c) => c.category === "privacy").length;
  const streamCount = chaosCases.filter((c) => c.category === "stream").length;
  const actionCount = chaosCases.filter((c) => c.category === "action").length;
  const totalChaosCount = chaosCases.length;

  const scenarios = {
    kyoto_initial: {
      id: "kyoto_initial",
      kind: "golden",
      tabLabel: "1. Kyoto 初次编排 (15 帧)",
      shortTab: "初次编排 · 15帧",
      badge: "AG-UI 1.0 · 初次策展",
      title: "KYOTO AFTER RAIN · 暗房杂志初次编排",
      description:
        "6 帧端侧语义摘要经 0 字节原图隐私门禁放行（端侧已折叠 2 帧重复/糊片），15 帧 AG-UI 1.0 连续流式生长出 A2UI v1.0 杂志画册与确定性同组调色策略。",
      outboundPayload: kyotoInput,
      events: kyotoSession,
    },
    kyoto_relayout: {
      id: "kyoto_relayout",
      kind: "relayout",
      tabLabel: "2. Patch-in-Place 重排 (10 帧)",
      shortTab: "原地重排 · 10帧",
      badge: "Patch-in-Place · 锁图保护",
      title: "极简留白原地重排 · 锁图与 -650K 100% 保留",
      description:
        "用户在锁定封面主图并手调 -650K 冷调后，下发「改成极简留白风，保留封面」：10 帧增量补丁仅重塑内页留白节奏，锁定封面与手调暗房参数零破坏。",
      outboundPayload: kyotoInput,
      baseEvents: kyotoSession,
      events: kyotoRelayout,
    },
    chaos_suite: {
      id: "chaos_suite",
      kind: "chaos",
      tabLabel: `3. ${totalChaosCount} 项混沌与防火墙自测`,
      shortTab: `混沌防火墙 · ${totalChaosCount}项`,
      badge: `Chaos · ${totalChaosCount}/${totalChaosCount} 拦截`,
      title: `${totalChaosCount} 项混沌与隐私防火墙反例自测`,
      description: `覆盖 ${privacyCount} 项零原图/零 GPS/零 PII 隐私防火墙违规、${streamCount} 项 AG-UI/A2UI 下行流越权与跳号畸形包、${actionCount} 项上行全量回传拦截，全部触发确定性 FallbackErrorCard 或隐私阻断。`,
      outboundPayload: kyotoInput,
      cases: chaosCases,
    },
  };

  const schemasBundle = {
    catalogSpec,
    agUiSchema,
    privacySchema,
    gradingSchema,
    artboardSchema,
  };

  const scenariosModule = [
    "// AUTO-GENERATED by apps/inspector/build.mjs from spec/ and fixtures/.",
    "// Do not hand-edit; run `pnpm run build:inspector` to re-sync.",
    "",
    `export const CATALOG_SPEC = ${JSON.stringify(catalogSpec, null, 2)};`,
    "",
    `export const SCHEMAS = ${JSON.stringify(schemasBundle, null, 2)};`,
    "",
    `export const ASSET_SAMPLES = ${JSON.stringify(ASSET_SAMPLE_MAP, null, 2)};`,
    "",
    `export const SCENARIOS = ${JSON.stringify(scenarios, null, 2)};`,
    "",
  ].join("\n");

  const canonicalGrading = fs.readFileSync(
    path.join(REPO_ROOT, "scripts/checks/grading-engine.mjs"),
    "utf8",
  );
  const gradingModule = [
    "// AUTO-SYNCED from scripts/checks/grading-engine.mjs by apps/inspector/build.mjs.",
    "// Do not hand-edit; run `pnpm run build:inspector` to re-sync.",
    "",
    canonicalGrading,
  ].join("\n");

  const textOutputs = [
    {
      relPath: "apps/inspector/data/scenarios.js",
      encoding: "utf8",
      content: scenariosModule,
    },
    {
      relPath: "apps/inspector/grading-engine.js",
      encoding: "utf8",
      content: gradingModule,
    },
  ];

  const binaryOutputs = SAMPLE_FILES.map((filename) => {
    const srcAbs = SAMPLE_SOURCE_DIRS.map((dir) => path.join(REPO_ROOT, dir, filename)).find((p) =>
      fs.existsSync(p),
    );
    if (!srcAbs) {
      throw new Error(`MISSING_SAMPLE_ASSET: ${filename}`);
    }
    return {
      relPath: `apps/inspector/samples/${filename}`,
      encoding: "binary",
      content: fs.readFileSync(srcAbs),
    };
  });

  return [...textOutputs, ...binaryOutputs];
}

function main() {
  const checkOnly = process.argv.includes("--check");
  const outputs = buildGeneratedOutputs();
  const drifts = [];

  for (const out of outputs) {
    const absPath = path.join(REPO_ROOT, out.relPath);
    if (checkOnly) {
      if (!fs.existsSync(absPath)) {
        drifts.push(`${out.relPath} (missing)`);
        continue;
      }
      if (out.encoding === "binary") {
        const existing = fs.readFileSync(absPath);
        if (!existing.equals(out.content)) {
          drifts.push(`${out.relPath} (binary mismatch)`);
        }
      } else {
        const existing = fs.readFileSync(absPath, "utf8");
        if (existing !== out.content) {
          drifts.push(`${out.relPath} (content drift)`);
        }
      }
    } else {
      fs.mkdirSync(path.dirname(absPath), { recursive: true });
      if (out.encoding === "binary") {
        fs.writeFileSync(absPath, out.content);
        console.log(`[SYNC] ${out.relPath} (${out.content.length} bytes)`);
      } else {
        fs.writeFileSync(absPath, out.content, "utf8");
        console.log(`[SYNC] ${out.relPath} (${Buffer.byteLength(out.content, "utf8")} bytes)`);
      }
    }
  }

  // Ensure no extra orphaned files exist in apps/inspector/samples/
  const samplesDir = path.join(REPO_ROOT, "apps/inspector/samples");
  if (fs.existsSync(samplesDir)) {
    const expectedSet = new Set(SAMPLE_FILES);
    for (const file of fs.readdirSync(samplesDir)) {
      if (!expectedSet.has(file)) {
        if (checkOnly) {
          drifts.push(`apps/inspector/samples/${file} (unexpected extra file)`);
        } else {
          fs.unlinkSync(path.join(samplesDir, file));
        }
      }
    }
  }

  if (checkOnly) {
    if (drifts.length > 0) {
      console.error("[FAILED] Inspector generated assets drifted from spec/, fixtures/, or sample assets:");
      for (const d of drifts) console.error(" -", d);
      console.error("Run `pnpm run build:inspector` to resynchronize.");
      process.exit(1);
    }
    console.log(
      `[OK] Inspector data, grading engine, and ${SAMPLE_FILES.length} sample photos are 100% synchronized with spec/, fixtures/, and sample assets.`,
    );
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main();
}
