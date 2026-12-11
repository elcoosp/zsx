# Forms

Form controls are ordinary components with typed props: `Input`/`Textarea`
(two-way `buffer={&ctx.field}`), `PasswordInput`, `NumberInput`
(parse-on-render to `*f32`), `Checkbox`, `Switch`, `Slider`,
`RadioGroup`, and `Select`. The a11y linter (ZSX0025) requires every
focusable control to have an accessible name — text content, a `text=`
prop, or a preceding `<Label>`.

Next: [State and signals](06-state.md).
