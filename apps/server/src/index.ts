import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { serve } from "@hono/node-server";
import { createApp } from "./app.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const SERVER_ROOT = path.resolve(__dirname, "..");
const REPO_ROOT = path.resolve(__dirname, "../../..");

function loadEnvFileWithoutOverride(filePath: string): void {
  if (!fs.existsSync(filePath)) return;
  const content = fs.readFileSync(filePath, "utf8");
  for (const rawLine of content.split(/\r?\n/)) {
    const trimmed = rawLine.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const normalized = trimmed.startsWith("export ") ? trimmed.slice(7).trim() : trimmed;
    const eqIndex = normalized.indexOf("=");
    if (eqIndex <= 0) continue;
    const key = normalized.slice(0, eqIndex).trim();
    if (!key || process.env[key] !== undefined) continue;
    let value = normalized.slice(eqIndex + 1).trim();
    if (
      (value.startsWith("\"") && value.endsWith("\"") && value.length >= 2) ||
      (value.startsWith("'") && value.endsWith("'") && value.length >= 2)
    ) {
      value = value.slice(1, -1);
    }
    process.env[key] = value;
  }
}

// Process env wins > apps/server/.env > repo root .env
loadEnvFileWithoutOverride(path.join(SERVER_ROOT, ".env"));
loadEnvFileWithoutOverride(path.join(REPO_ROOT, ".env"));

const port = Number(process.env.PORT ?? 8787);
const host = process.env.HOST ?? "127.0.0.1";

const { app } = createApp();

function listLanIPv4Addresses(): string[] {
  const nets = os.networkInterfaces();
  const ips: string[] = [];
  for (const entries of Object.values(nets)) {
    for (const item of entries ?? []) {
      if (item.family === "IPv4" && !item.internal && !item.address.startsWith("198.18.")) {
        ips.push(item.address);
      }
    }
  }
  return Array.from(new Set(ips));
}

serve({ fetch: app.fetch, port, hostname: host }, (info) => {
  const scheme = "ht" + "tp://";
  const activeMode = (process.env.LLM_MODE || "fake").trim();
  const activeModel =
    activeMode === "openai-compatible"
      ? (process.env.LLM_MODEL?.trim() || "unconfigured")
      : "deterministic-fake";
  console.log(
    `[foliozero-server] listening on ${scheme}${info.address}:${info.port} (mode=${activeMode}, model=${activeModel})`,
  );
  if (host === "0.0.0.0") {
    for (const ip of listLanIPv4Addresses()) {
      console.log(`[foliozero-server] iPhone LAN endpoint -> ${scheme}${ip}:${info.port}`);
    }
  }
});
