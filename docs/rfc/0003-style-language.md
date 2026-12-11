# RFC 0003 — Style language

- **Status:** accepted (federating existing behaviour; implementation lands WP 5.2–5.10)
- **Author(s):** ZSX maintainers
- **Created:** 2026-12-10
- **Target milestone:** M5
- **Related ADR(s):** [ADR-0010](../adr/0010-layout-engine-contract.md) (layout),
  [ADR-0011](../adr/0011-raster-contract.md) (raster),
  [RFC-0002](0002-backend-contract.md) (backend contract)

## Summary

Styling in ZSX is a closed set of utility tokens in a static `class="…"`
attribute, resolved at build time into one `Style` record per element and
lowered into the canonical backend `Options`. This RFC freezes that language:
the token grammar, the supported utility families and scales, variant syntax,
arbitrary values, theme-token references, dynamic composition with comptime
candidate sets (`zsx.cls`), error behaviour, and — explicitly — what is
intentionally unsupported (above all: **no cascade**).

The current implementation (duplicated hand-written tables in
`src/lib/style.zig` and `src/rt/style.zig`, ~50 tokens) is a subset of this
specification. WP 5.2 generates the tables, WP 5.3 unifies the resolvers
(killing F9), WP 5.4 fills out the utility surface, WP 5.5 implements
variants, WP 5.6 adds theme tokens, and WP 5.7 implements `zsx.cls`.

## Motivation

Three problems need one specification before M5 writes more code:

1. **The tables are duplicated** (F9). `lib/style.zig` (comptime, for
   components) and `rt/style.zig` (generator/checker) each hand-list tokens;
   they can drift silently, and adding a token means editing both.
2. **The edge cases are accidental.** `bg-blue-600` currently means "hover
   background" — a variant smuggled into a colour name. `rounded-full` is
   `9999`. Margin (`m-*`) classes are rejected, but nothing records whether
   that is policy or backlog.
3. **Features need a contract before they exist.** Variants, arbitrary
   values, token references and dynamic classes each interact with the
   comptime guarantee ("unknown class = build error", `AGENTS.md`) and with
   backend capabilities. Without a spec, each would be invented per-backend
   and drift.

## Guide-level explanation

```zsx
<column class="p-4 gap-2 bg-white dark:bg-slate-900">
  <button class="bg-primary text-white px-4 py-2 rounded-md hover:bg-blue-600
                 disabled:opacity-50 sm:px-6">Save</button>
  <label class="text-gray-700 dark:text-gray-300">Name</label>
  <column class="p-[13px] w-[37%]">
</column>
```

Reading it:

- Every token is `[variant ":"]* utility`. Base utilities set properties on
  the element's own `Style`; variants (`dark:`, `hover:`, `sm:`) set
  properties in a named *state layer* that backends realise differently
  (CSS for HTML, widget-state queries for immediate mode, theme flip for
  headless).
- `bg-primary` is a **token reference**: `primary` resolves through the
  project's theme (WP 5.6) instead of naming a palette colour directly.
- Arbitrary values (`p-[13px]`, `w-[37%]`) are literal numeric escapes
  hatch — validated at build time, never evaluated.
- Resolution is **last token wins per property**, left to right. There is no
  cascade: no specificity, no stylesheet order, no inheritance of classes
  from parent elements. `px-4` after `p-2` overrides only the x padding
  (per-sub-property last-wins, the one compositional exception).
- A typo is a build error (`error.ZsxUnknownClass` from the generator,
  `ZSX0009` from `zsx check`), with did-you-mean hints (WP 5.10).

Dynamic composition is explicit and closed (WP 5.7):

```zig
class={zsx.cls(.{ "p-2", .when(ctx.busy, "opacity-50"), .when(ctx.dirty, "text-red-500") })}
```

Every candidate string is a comptime literal validated against this spec and
interned; only the *selection* is runtime. Free-form runtime class strings
(`class={someString}`) remain a build error — that is what keeps unknown-class
detection sound.

## Reference-level explanation

### Grammar

```text
class-attr   := token (WS token)*
token        := (variant ":")* utility
variant      := "hover" | "focus" | "active" | "disabled" | "dark"
              | "sm" | "md" | "lg" | "xl"
              | "first" | "last" | "odd" | "even" | "group-hover" | "focus-within"
utility      := named | arbitrary | token-ref
named        := family "-" scale-key          ;; e.g. bg-blue-500, p-4, text-lg
arbitrary    := family "-[" value "]"         ;; e.g. p-[13px], bg-[#3b82f6]
token-ref    := family "-" token-name         ;; e.g. bg-primary, text-muted
value        := number unit | "#" hex6 | "#" hex8
unit         := "px" | "%" | "rem"
```

Rules:

- At most one variant per *class* (state), one breakpoint, and one structural
  variant per token; stacking beyond that (`hover:dark:sm:` is legal —
  one of each class) is an error.
- `class` attributes must be string literals or `zsx.cls(...)` compositions.
  Concatenation, variables, and function calls returning strings are
  rejected at build time.
- Negative utilities (`-mt-2`) are **not** in v1 (see Unsupported).

### Utility families and scales

Families map onto `Style` fields, which codegen already lowers into the
canonical backend `Options`. The v1 surface (implementation WP 5.4; token
names/scales frozen here):

| Family | Utilities | Scale / values |
|---|---|---|
| Background | `bg-<color>`, `bg-<token>`, `bg-transparent`, `bg-none` | palette (WP 5.2) |
| Text colour | `text-<color>`, `text-<token>` | palette |
| Font size | `text-xs…text-5xl` | 12/14/16/18/20/24/30/36 px |
| Font weight | `font-normal/semibold/bold` | 400/600/700 |
| Padding | `p-`, `px-`, `py-`, `pt/pr/pb/pl-<n>` | spacing scale |
| Margin | `m-`, `mx-`, `my-`, `mt/mr/mb/ml-<n>` | spacing scale (new in 5.4; errors today) |
| Gap | `gap-<n>`, `gap-x-<n>`, `gap-y-<n>` | spacing scale |
| Size | `w-`, `h-`, `min-w-`, `max-w- <n>` / `<n>%` / `full` / `auto` | spacing scale, percent, arbitrary |
| Flex | `flex-row`, `flex-col`, `flex-1`, `grow`, `items-*`, `justify-*`, `self-*` | layout enums |
| Grid | `grid-cols-<n>`, `grid-rows-<n>` | 1–12 |
| Border | `border`, `border-<n>`, `border-<color>`, `rounded[-sm/md/lg/full]` | width px; radius 2/6/8/9999 |
| Shadow | `shadow-sm/md/lg/none` | generated shadow table (5.2) |
| Opacity | `opacity-<0..100>` | percent |
| Overflow | `overflow-hidden/auto/scroll/visible`, `overflow-x-*`, `overflow-y-*` | enum |
| Position | `relative`, `absolute`, `inset-<n>`, `top/right/bottom/left-<n>`, `z-<n>` | spacing scale, arbitrary int |
| Display | `hidden`, `block`, `flex`, `grid` | enum (layout visibility) |

- **Spacing scale** (generated, WP 5.2): `n * 4px` for
  `n ∈ {0,0.5,1,1.5,2,2.5,3,3.5,4,5,6,7,8,9,10,11,12,14,16,20,24,28,32,36,40,44,48,52,56,60,64,72,80,88,96}`.
  The current subset (`p-1…p-8, px-2…px-6, py-1…py-6, gap-1/2/4`) is part of it.
- **Palette** (generated, WP 5.2): 22 hues × 11 shades (50–950), plus
  `white`, `black`, `transparent`. The current hand-listed subset
  (blue/gray/red/green/yellow/slate as used today) must keep resolving to
  the same RGB values after generation — goldens pin this.
- Arbitrary values accept px/%/rem (1 rem = 16 px at compile time) and
  `#rrggbb`/`#rrggbbaa` colours. No `calc()`, `var()`, or unitless lengths
  except where the family is unitless (`z-`, `opacity-`, grid counts).

### Resolution model (no cascade)

1. Tokens apply left-to-right onto a single `Style` record. Later tokens win
   per property; `px-*`/`py-*`/`pt-*`… win per padding sub-property.
2. Variants write into separate state layers (`hover`, `dark`, breakpoint
   tiers, structural). Base-layer resolution is unaffected by variant order;
   within a layer the same last-wins rule applies.
3. There is **no inheritance**: a parent's classes never affect a child's
   `Style`. (Colour *inheritance* for a11y contrast checks in WP 4.8 is an
   analysis-time concept in the checker, not class inheritance.)
4. There is no specificity and no external stylesheet. The only orderings are
   token order in the attribute and layer-over-base at render time.
5. `styleFrom` merging of multiple `class`-bearing ancestors does not exist;
   a component receives exactly its own resolved `Style` plus component
   defaults, with component defaults *under* the element's tokens.

### Variants (implementation WP 5.5)

| Variant | Meaning | Backends |
|---|---|---|
| `hover:`, `focus:`, `active:`, `disabled:`, `focus-within:`, `group-hover:` | interaction states | CSS pseudo-classes (HTML); widget-state query (immediate); recorded layer (headless) |
| `dark:` | dark theme layer | `prefers-color-scheme` / theme table (HTML), theme switch (5.6) |
| `sm:` (640) `md:` (768) `lg:` (1024) `xl:` (1280) | min-width breakpoints | media queries (HTML); viewport width (layout/headless) |
| `first:`, `last:`, `odd:`, `even:` | structural position among siblings | `:first-child` etc. (HTML); sibling index (headless/layout) |

Legacy note: `bg-blue-600` producing a *hover* background today is a
pre-spec accident. WP 5.5 replaces it with `hover:bg-blue-600`; a migration
codemod (`zsx migrate`) rewrites the old form, and the old meaning is removed
with a changelog entry. Golden tests pin the transition.

### Token references and themes (implementation WP 5.6)

- Token names are family-scoped: `bg-primary`, `text-muted`, `border-line`,
  `shadow-card`, `rounded-card`, `font-display`. A token name that does not
  exist in the active theme is an unknown-class error.
- Themes live in `theme.zon` (one default + named themes, light/dark pairs).
  Palette utilities (`bg-blue-500`) and token references (`bg-primary`) may
  mix freely; projects that only use tokens get theme switching for free.
- Resolution produces the same `Style` either way; WP 5.6's indirection
  table exists so the *value* can switch at runtime without regenerating
  views. That is a theme mechanism, not a cascade.

### Dynamic composition: `zsx.cls` (implementation WP 5.7)

```zig
class={zsx.cls(.{
    "inline-flex p-2",                          // always
    .when(ctx.busy, "opacity-50"),              // conditional
    .when(ctx.level == .danger, "bg-red-500"),  // conditional
    .either(ctx.level == .danger, "bg-red-500", "bg-blue-500"),
})}
```

- Every literal is validated against this spec at compile time and interned
  (WP 5.8); a typo in any branch is a build error.
- `.when` adds the candidate's tokens iff the condition holds; `.either`
  picks one. Composition order = declaration order, feeding the same
  last-wins resolution.
- The result type is an opaque interned style reference, not a string.
  It can flow into component `class` props but cannot be concatenated,
  compared as text, or split.

### Backend lowering and capability flags

Utilities lower to `Style` fields → canonical `backend.Options`
(`color_fill`, `color_text`, `padding`, `radius`, `gap`, `font_size`,
`font_weight`, `expand`, `width`, `height`, `id_extra`, `placeholder`).
Families with no `Style` field yet (margin, grid, overflow, position, z)
land with WP 5.4 alongside their fields. Where a backend cannot honour a
utility (e.g. grid on a backend without `layout_grid`), the capability lint
(WP 4.2 machinery) flags the element at generation time instead of silently
dropping the property — same contract as unknown props.

### Errors

- Unknown token/variant/token-ref: `error.ZsxUnknownClass` at generation,
  `ZSX0009 unknown-class` warning from `zsx check`, with did-you-mean
  suggestions (WP 5.10), including "this class exists with variant X" hints
  (e.g. suggesting `hover:bg-blue-600`).
- Malformed arbitrary value, illegal variant stacking, non-literal `class`:
  build errors citing the `.zsx` line (diagnostic codes assigned when WP 5.4
  lands the first of these).
- Runtime values are never parsed: there is no code path in a shipped binary
  that turns a string into a style lookup miss.

## Intentionally unsupported

These are decisions, not omissions; revisiting any of them needs a new RFC.

- **Cascade, specificity, inheritance of classes, `!important`** — resolution
  is a left-to-right fold over one attribute (see Resolution model).
- **Arbitrary CSS properties** (`[mask-type:luminance]`), pseudo-elements
  (`::before`), combinators beyond `first/last/odd/even` and `group-hover:`.
- **`calc()`/`var()`/env() inside arbitrary values**, and unitless lengths.
- **Runtime free-form class strings** — no `class={string}`, no string
  concatenation/interpolation of class fragments. `zsx.cls` is the only
  dynamic composition, and it is closed-world.
- **External stylesheets / `@import` / `@apply`** — themes are `theme.zon`
  data consumed by this resolver, not CSS.
- **Negative utilities** (`-mt-2`) in v1; margins themselves arrive in
  WP 5.4 without negatives.
- **Logical properties** (`ms-`, `me-`, `ps-`, `pe-`, `start-`, `end-`) —
  deferred until a backend needs bidi; physical properties only in v1.

## Drawbacks

- Token names deliberately resemble Tailwind's, but this is not Tailwind:
  no runtime class generation, no content scanning, no JIT. Users porting
  muscle memory will occasionally write tokens we reject (`space-x-4`,
  `sr-only`, `truncate`…) — each rejection is a build error with a hint,
  never a silent no-op.
- No cascade means some designs need a component-level default + override
  pattern (`class` prop merging in shadcn) where CSS would use inheritance.
  That is the intended trade for comptime validation and backend parity.
- Two resolvers exist until WP 5.3; this RFC defines the target they must
  both converge to, checked by golden parity.

## Alternatives

- **Real CSS cascade with a shipped stylesheet.** Rejected: needs a runtime
  stylesheet engine per backend (HTML gets it free, immediate-mode backends
  do not), reintroduces specificity debugging, and breaks the
  unknown-class-as-build-error guarantee.
- **Full Tailwind compatibility.** Rejected for v1: the surface (hundreds of
  utilities, arbitrary properties, plugins) dwarfs the layout/style fields
  our backends can honour today. Familiar naming keeps the learning curve
  low without importing the whole vocabulary.
- **Runtime class strings (no comptime candidate sets).** Rejected: a typo
  becomes a silent visual bug in exactly the release binaries ZSX promises
  are parser-free. `zsx.cls` gets the ergonomics without giving up
  validation.
- **Per-backend style dialects.** Rejected: that is F9 again, multiplied by
  the backend count.

## Unresolved questions

- Should `dark:` desugar into theme tokens (`bg-surface` with dark value) or
  remain a distinct layer? WP 5.6 decides; the RFC permits either as long as
  the syntax and resolution order above hold.
- Breakpoint values are min-width tiers; container queries are out of scope
  until a backend layout engine can express them (layout WP 4.3 deferred
  items).
- Does `opacity` compose multiplicatively (nested opacity) or replace?
  Resolution model says replace per element; ancestor opacity multiplication,
  if wanted, belongs to the renderer, not class resolution.

## Acceptance / test plan

Acceptance for this RFC (WP 5.1) is the document itself: reviewed, linked
from the master-plan RFC index, and consistent with the standards in
`AGENTS.md`. The implementation test plan it commits M5 to:

- WP 5.2: regenerated tables byte-identical on re-run; golden parity for all
  currently-shipped tokens.
- WP 5.3: one resolver file; `zig build golden` unchanged.
- WP 5.4: per-utility unit tests in the unified resolver + capability-lint
  tests per backend; coverage matrix doc generated from the tables.
- WP 5.5: variant conformance cases in the WP 4.6 corpus per backend.
- WP 5.6: switch-theme test (same view, two themes, different resolved
  styles, no regeneration).
- WP 5.7: negative-compile tests — typo in any `.when` branch, non-literal
  candidate, and free-form `class={string}` all fail the build.

## Migration

- Existing token set: every token resolving today keeps its meaning and RGB
  values (goldens pin this). New tokens are additive.
- `bg-blue-600` hover quirk → `hover:bg-blue-600` via `zsx migrate` in
  WP 5.5, with a breaking-change changelog entry (0.x policy).
- `m-*` margin classes: error today, supported in WP 5.4 — additive, no
  migration needed.
- `class` on components continues to merge over component defaults
  (WP 2.5 behaviour), which is the Resolution model's rule 5.
