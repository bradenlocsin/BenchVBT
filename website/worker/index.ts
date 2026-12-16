import handler from "vinext/server/fetch-handler";
import { runWithConnectorBinding } from "../lib/connector-context";
import type { ConnectorBinding } from "../lib/connector-contract.mjs";
import { addSecurityHeaders } from "../lib/security-headers.mjs";

const worker = {
  async fetch(request: Request, env: Cloudflare.Env, ctx: ExecutionContext<{ CONNECTORS?: ConnectorBinding }>) {
    const url = new URL(request.url);
    // Cloudflare's Always Use HTTPS covers plain HTTP at the edge. This keeps
    // the public hosts on HTTPS even if that zone setting is turned off.
    if (url.hostname === "www.repvel.app" || (url.hostname === "repvel.app" && url.protocol === "http:")) {
      url.host = "repvel.app";
      url.protocol = "https:";
      url.port = "";
      return Response.redirect(url.href, 308);
    }
    if (env.REPVEL_RELEASE) {
      // Only the Sites proxy may assert a ChatGPT identity. On our own Worker
      // nothing vouches for these headers, so a client must not supply them.
      const trusted = new Headers(request.headers);
      for (const name of [...trusted.keys()]) {
        if (name.startsWith("oai-authenticated-")) trusted.delete(name);
      }
      request = new Request(request, { headers: trusted });
    }
    let binding = ctx.props?.CONNECTORS;
    // Local preview emulates the same request-scoped capability. This branch and
    // the auxiliary service binding are absent from production builds.
    if (import.meta.env.DEV && !binding && env.CONNECTORS) {
      const preview = env.CONNECTORS;
      const expiresAt = Date.now() + 60_000;
      binding = {
        async getContext() {
          if (Date.now() >= expiresAt) return { status: "request_context_expired" };
          return preview.getContext?.() ?? { status: "binding_unavailable" };
        },
        async invoke(connectorId, actionName, args) {
          if (Date.now() >= expiresAt) {
            return { status: "request_context_expired", message: "This request has expired. Please try again." };
          }
          return preview.invoke(connectorId, actionName, args);
        },
      };
    }
    const response = await runWithConnectorBinding(binding, () => handler.fetch(request, env, ctx));
    const result = new Response(response.body, response);
    addSecurityHeaders(result.headers);
    if (!env.REPVEL_RELEASE) return result;

    result.headers.set("X-Repvel-Release", env.REPVEL_RELEASE);
    if (url.hostname.endsWith(".workers.dev")) {
      result.headers.set("X-Robots-Tag", "noindex");
    }
    return result;
  },
};

export default worker;
