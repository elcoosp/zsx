//! The flat markup AST consumed by codegen.
//!
//! The recovery CST (`cst.zig`) is the only parser; `cst.lowerBlock` produces
//! this shape with control-flow markers flattened into sibling `expression`
//! children. Types live here (rather than in the retired fail-fast parser) so
//! codegen, style, HIR, source maps and test helpers share one definition.

/// One attribute value: a bare attribute (`boolean`), a quoted string, or a
/// `{expression}` (the braces are not included).
pub const AttributeValue = union(enum) {
    boolean,
    string: []const u8,
    expression: []const u8,
};

pub const Attribute = struct {
    name: []const u8,
    value: AttributeValue,
    /// Absolute byte offset of the attribute name; 0 when unknown.
    span_off: usize = 0,
};

pub const Child = union(enum) { element: Element, text: []const u8, expression: []const u8 };

pub const Element = struct {
    tag: []const u8,
    attributes: []Attribute,
    children: []Child,
    /// Absolute byte offset of the opening `<` when produced by lowering;
    /// 0 when unknown. Used by `.zsxmap`.
    span_off: usize = 0,
};
