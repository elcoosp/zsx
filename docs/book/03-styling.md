# Styling

Classes are utility tokens resolved at build time per
[RFC-0003](../rfc/0003-style-language.md): no cascade, last token wins per
property, unknown tokens are build errors. Variants (`hover:`, `dark:`,
breakpoints), arbitrary values (`p-[13px]`), theme tokens (`bg-primary`)
and dynamic composition (`zsx.cls`) are all part of the language.
Unknown-class warnings from `zsx check` suggest the nearest known class.

Next: [Backends](04-backends.md).
