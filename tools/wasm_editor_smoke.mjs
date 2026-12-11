// Node smoke for the in-browser editor module (WP 9.6): instantiates
// zsx-wasm-editor.wasm and drives zsx_check / zsx_format exactly as
// docs/editor.html does in the browser.
import { readFileSync } from "node:fs";

const file = process.argv[2] ?? "zig-out/bin/zsx-wasm-editor.wasm";
const bytes = readFileSync(file);
const { instance } = await WebAssembly.instantiate(bytes, {});
const ex = instance.exports;
const mem = new Uint8Array(ex.memory.buffer);
const enc = new TextEncoder();
const dec = new TextDecoder();

function callWith(fn, source) {
  const data = enc.encode(source);
  if (data.length > ex.zsx_scratch_cap()) throw new Error("source exceeds scratch buffer");
  new Uint8Array(ex.memory.buffer).set(data, ex.zsx_scratch_ptr());
  const n = fn(ex.zsx_scratch_ptr(), data.length);
  return dec.decode(new Uint8Array(ex.memory.buffer).subarray(ex.zsx_buf_ptr(), ex.zsx_buf_ptr() + n));
}

const bad = 'pub fn view(ui: anytype, c: anytype, ctx: anytype) void { zsx!{ <column><label>Hi</column> } }';
const diags = callWith(ex.zsx_check, bad);
if (!diags.includes("ZSX")) throw new Error("expected diagnostics, got: " + diags);
console.log("check(bad) ->", diags.trim().split("\n")[0]);

const good = 'pub fn view(ui: anytype, c: anytype, ctx: anytype) void {\n    zsx!{\n        <column>\n            <label>Hi</label>\n        </column>\n    }\n}\n';
const ok = callWith(ex.zsx_check, good);
if (ok.trim() !== "ok") throw new Error("expected ok, got: " + ok);
console.log("check(good) -> ok");

const messy = 'pub fn view(ui: anytype, c: anytype, ctx: anytype) void {\nzsx!{\n<column>\n<label>Hi</label>\n</column>\n}\n}\n';
const formatted = callWith(ex.zsx_format, messy);
if (!formatted.includes("    <column>") && !formatted.includes("\n        <column>")) {
  throw new Error("format did not indent, got:\n" + formatted);
}
console.log("format(messy) -> indented ok");
console.log("wasm editor smoke ok");
