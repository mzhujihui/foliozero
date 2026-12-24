import os from "node:os";
import { serve } from "@hono/node-server";
import { createApp } from "./app.js";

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
  console.log(
    `[foliozero-server] listening on ${scheme}${info.address}:${info.port} (mode=${process.env.LLM_MODE || "fake"})`,
  );
  if (host === "0.0.0.0") {
    for (const ip of listLanIPv4Addresses()) {
      console.log(`[foliozero-server] iPhone LAN endpoint -> ${scheme}${ip}:${info.port}`);
    }
  }
});
