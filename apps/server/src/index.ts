import { serve } from "@hono/node-server";
import { createApp } from "./app.js";

const port = Number(process.env.PORT ?? 8787);
const host = process.env.HOST ?? "127.0.0.1";

const { app } = createApp();

serve({ fetch: app.fetch, port, hostname: host }, (info) => {
  console.log(
    `[foliozero-server] listening on http://${info.address}:${info.port} (mode=${process.env.LLM_MODE || "fake"})`,
  );
});
