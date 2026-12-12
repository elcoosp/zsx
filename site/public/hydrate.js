// ZSX hydration client runtime (WP 7.6 depth).
//
// SSR HTML from the html adapter carries stable `data-id="<n>"` anchors on
// elements whose generated code set `id_extra` (WP 7.4 retained bindings are
// addressed by the same ids). This client walks those anchors in document
// order, verifies them against the id set the retained view expects, and
// patches bound text nodes in place — no representational rebuild.
//
// Usage:
//   const report = ZsxHydrate.hydrate(document, {
//     expectedIds: [11, 42],
//     bindings: { "42": () => signal.get() },   // id -> () => text
//   });
//   // report = { ok, patched: [42], missing: [...], mismatches: [...] }
(function (global) {
  "use strict";

  function collectAnchors(root) {
    var nodes = root.querySelectorAll("[data-id]");
    var anchors = [];
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      var raw = el.getAttribute("data-id");
      var id = parseInt(raw, 10);
      if (!isNaN(id)) anchors.push({ id: id, el: el });
    }
    return anchors;
  }

  function hydrate(root, spec) {
    var expected = (spec && spec.expectedIds) || [];
    var bindings = (spec && spec.bindings) || {};
    var anchors = collectAnchors(root);
    var gotIds = anchors.map(function (a) { return a.id; });

    var mismatches = [];
    var missing = [];
    for (var i = 0; i < expected.length; i++) {
      if (gotIds.indexOf(expected[i]) === -1) missing.push(expected[i]);
    }
    var sameOrder = gotIds.length === expected.length;
    if (sameOrder) {
      for (var j = 0; j < expected.length; j++) {
        if (gotIds[j] !== expected[j]) { sameOrder = false; break; }
      }
    }
    if (!sameOrder) mismatches.push({ expected: expected.slice(), got: gotIds.slice() });

    var patched = [];
    for (var k = 0; k < anchors.length; k++) {
      var binding = bindings[String(anchors[k].id)];
      if (binding) {
        anchors[k].el.textContent = binding();
        patched.push(anchors[k].id);
      }
    }
    if (spec && spec.onMismatch && mismatches.length) spec.onMismatch(mismatches);
    return { ok: mismatches.length === 0 && missing.length === 0, patched: patched, missing: missing, mismatches: mismatches, ids: gotIds };
  }

  global.ZsxHydrate = { collectAnchors: collectAnchors, hydrate: hydrate };
})(typeof window !== "undefined" ? window : globalThis);
