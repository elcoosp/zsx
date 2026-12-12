// Postbuild: prefix any remaining root-relative href/src URLs in dist HTML
// with the GitHub Pages project base (/zsx). Astro/Starlight already emit
// base-prefixed URLs for routed content; this covers plugin-generated
// links (e.g. related-reading cards from the native pipeline) that assume
// a root deployment. Deterministic string rewrite over built HTML only.
import { readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const dist = new URL('../dist', import.meta.url).pathname;
const base = '/zsx';
let rewritten = 0;

function walk(dir) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) walk(full);
    else if (entry.name.endsWith('.html')) {
      const html = readFileSync(full, 'utf8');
      const fixed = html
        .replaceAll('href="/', `href="${base}/`)
        .split(`href="${base}${base}/`)
        .join(`href="${base}/`)
        .replaceAll('src="/', `src="${base}/`)
        .split(`src="${base}${base}/`)
        .join(`src="${base}/`)
        // Search-palette data (data-cmdk-pages JSON) carries root-relative
        // page URLs that the client navigates to directly.
        .replaceAll('"url":"/', `"url":"${base}/`)
        .split(`"url":"${base}${base}/`)
        .join(`"url":"${base}/`);
      if (fixed !== html) {
        rewritten++;
        writeFileSync(full, fixed);
      }
    }
  }
}

walk(dist);
console.log(`fix-base-links: rewrote ${rewritten} file(s)`);
