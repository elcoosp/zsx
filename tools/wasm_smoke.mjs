// Node smoke test for the wasm retained-render module (WP 7.5/9.6):
// instantiates zsx-wasm-hello.wasm, drives the exported signal setter
// (the same entry a DOM input handler would call), renders, and checks
// the static buffer contents.
import { readFileSync } from "node:fs";

const bytes = readFileSync(process.argv[2]);
const { instance } = await WebAssembly.instantiate(bytes, {});
const ex = instance.exports;
if (typeof ex.zsx_render !== "function") throw new Error("missing zsx_render export");
const enc = new TextEncoder();
const dec = new TextDecoder();
const msg = enc.encode("hi from node");
const base = ex.zsx_buf_ptr();
new Uint8Array(ex.memory.buffer).set(msg, base + 4096);
ex.zsx_set_text(base + 4096, msg.length);
const len = ex.zsx_render();
const mem = new Uint8Array(ex.memory.buffer);
const out = dec.decode(mem.slice(ex.zsx_buf_ptr(), ex.zsx_buf_ptr() + len));
if (!out.includes("hi from node")) {
  console.error("unexpected render output:", JSON.stringify(out));
  process.exit(1);
}
console.log("wasm smoke ok:", JSON.stringify(out));
