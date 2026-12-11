// Node smoke for the DOM hydration client (WP 7.6): drives docs/hydrate.js
// over a minimal fake DOM with the same querySelectorAll/getAttribute/
// textContent surface the client uses, on SSR-shaped markup.
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../docs/hydrate.js", import.meta.url), "utf8");
const ZsxHydrate = new Function(src + "; return globalThis.ZsxHydrate;")();

class El {
  constructor(id, text) { this.id = id; this.textContent = text; }
  getAttribute(name) { return name === "data-id" ? String(this.id) : null; }
}
const root = { querySelectorAll: () => [new El(11, "old"), new El(42, "Go"), new El(7, "x")] };

let signal = "fresh text";
const report = ZsxHydrate.hydrate(root, {
  expectedIds: [11, 42, 7],
  bindings: { "42": () => signal },
});
if (!report.ok) throw new Error("expected ok, got " + JSON.stringify(report));
if (report.patched.length !== 1 || report.patched[0] !== 42) throw new Error("patch mismatch " + JSON.stringify(report));

const bad = ZsxHydrate.hydrate(root, { expectedIds: [42, 11, 7], bindings: {} });
if (bad.ok || bad.mismatches.length !== 1) throw new Error("order mismatch not detected");

const short = ZsxHydrate.hydrate(root, { expectedIds: [11, 42, 7, 99], bindings: {} });
if (short.ok || !short.missing.includes(99)) throw new Error("missing id not detected");

console.log("hydrate smoke ok:", JSON.stringify(report));
