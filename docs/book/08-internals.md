# Internals: how the compiler works

Pipeline: lossless segmentation → tolerant scan → CST (the only parser,
with error recovery) → lowered AST → HIR → codegen. The generator aligns
output lines with `.zsx` source lines (I1) and emits a `.zsxmap` source
map for diagnostic remapping. `zsx inspect` dumps both the HIR and the
accessibility tree for any file; `zsx check --explain-cost` reports the
HIR static/dynamic ratio.

Back to [The ZSX Book](README.md).
