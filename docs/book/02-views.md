# Views and markup

The grammar is specified in [RFC-0001](../rfc/0001-markup-grammar.md).
In short: one root element per `zsx!{}` block, `{if}`/`{for}`/`{switch}`
control flow, `{expr}` holes, slots for components whose children are
callbacks, and events as `on:click={expr}`. The checker
(`zsx check`) validates structure without compiling; `zsx fmt` formats
canonically.

Next: [Styling](03-styling.md).
