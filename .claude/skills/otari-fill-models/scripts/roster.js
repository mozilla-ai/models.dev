// Pass this whole function to the Playwright MCP tool browser_evaluate, with
// PROVIDER replaced by the Otari provider name (for example "deepinfra").
// It only sends one GET. It returns one line per model that is unpriced, has
// no type, or is switched off, then a line of totals.
// Columns: model | vendor | type | enabled | disabled_reason | input | output | unit | price_source | created_at
async () => {
  const provider = "PROVIDER";
  // The dashboard talks to a regional API host. Take it from the page's own requests.
  const seen = performance.getEntriesByType("resource").map((e) => e.name).find((u) => /\/api\/v1\/(hosted-providers|organizations)/.test(u));
  const base = seen ? new URL(seen).origin : "https://eu.api.otari.ai";
  const r = await fetch(`${base}/api/v1/hosted-providers/${encodeURIComponent(provider)}/models?limit=1000`, { credentials: "include" });
  if (!r.ok) return `HTTP ${r.status} from ${base}: ${(await r.text()).slice(0, 300)}`;
  const j = await r.json();
  const rows = j.data
    .filter((m) => !m.enabled || m.type == null || m.input_price_per_million == null)
    .map((m) => [m.model, m.vendor, m.type ?? "", m.enabled, m.disabled_reason ?? "", m.input_price_per_million ?? "", m.output_price_per_million ?? "", m.unit ?? "", m.price_source ?? "", (m.created_at || "").slice(0, 10)].join(" | "));
  return rows.join("\n") + `\nTOTAL ${j.data.length} models, ${rows.length} listed above; types ${JSON.stringify(j.type_counts)}; api ${base}`;
}
