# Rime API Reference

Rime 0.1.0 is a zero-dependency Luau schema validation library modeled on Zod that maintains a frozen JSON Schema 2020-12 definition table on every schema.

The core library uses only standard Luau primitives without host-specific imports or Roblox globals, so it runs identically on Roblox, Lune, and Lute. It targets strict Luau type checking under the new type solver with zero type errors and zero lint warnings.

## Package Metadata

- **Scope / Name:** `rime/rime`
- **Version:** `0.1.0`
- **License:** MIT
- **Target:** Pure Luau (`luau`)
- **Dependencies:** None

## Immutability and Value Cloning

- The root `rime` module table, every schema object, and every `schema.definition` table (including nested arrays and objects) are deeply frozen (`table.freeze`) at construction time.
- Every chained check method (`:min`, `:max`, `:length`, `:regex`, `:gt`, `:lt`, `:int`, `:multipleOf`) returns a fresh frozen schema without modifying the original schema. Base schemas can be shared and extended safely.
- When `parse` or `safeParse` succeeds on a table value, Rime deep-clones the table while preserving cyclic references so mutating validated output never mutates caller-owned inputs.

## Schema Interface

Every schema exposes the following read-only property and methods:

| Member | Signature | Description |
| --- | --- | --- |
| `Schema.definition` | `read JsonSchema` | Frozen JSON Schema 2020-12 table built eagerly from the schema's rules. |
| `Schema:parse` | `(input: unknown) -> T` | Validates `input`. Returns the validated value (deep-cloning tables with cycle preservation) or raises a `RimeError` table carrying all issues. |
| `Schema:safeParse` | `(input: unknown) -> SafeParseResult<T>` | Validates `input` without throwing. Returns `{ success = true, data = T }` on success, or `{ success = false, issues = { Issue } }` on failure. |
| `Schema:check` | `(input: unknown) -> { Issue }` | Validates `input` and returns `{}` when valid or the full list of `Issue` records when invalid. |

### Catching `RimeError` from `parse`

```luau
--!strict

local rime = require("@pkg/rime")

local port = rime.integer():min(1):max(65535)

local ok, result = pcall(function()
	return port:parse(0)
end)

if not ok then
	local err = result :: rime.ParseError
	print(err.name) -- "RimeError"
	print(tostring(err)) -- "Value must be at least 1."
	print(#err.issues) -- 1
end
```

## Primitive Builders

All builders are exposed on the frozen `rime` module table.

### `rime.string() -> StringSchema`

- **Default:** Accepts any string with no length or pattern rules.
- **JSON Schema:** `{ type = "string" }`
- **Failure on non-string:** `code = "invalid_type"`, `keyword = "type"`, `schemaPath = "#/type"`.

### `rime.number() -> NumberSchema`

- **Default:** Accepts any finite number with no range or multiple rules.
- **JSON Schema:** `{ type = "number" }`
- **Finite-only rule:** Rejects non-numbers as well as `NaN`, `math.huge` (`+inf`), and `-math.huge` (`-inf`) immediately with `code = "invalid_type"`, `keyword = "type"`, `schemaPath = "#/type"`.

### `rime.integer() -> NumberSchema`

- **Default:** Accepts any finite whole number (including `1.0`), with no range or multiple rules.
- **JSON Schema:** `{ type = "integer" }`
- **Validation rules:** Rejects non-numbers, `NaN`, `+inf`, and `-inf` immediately with `invalid_type`. Rejects finite fractional numbers with `code = "invalid_type"`, `keyword = "type"`, `schemaPath = "#/type"` alongside any failing numeric range or `multipleOf` constraints.

### `rime.boolean() -> Schema<boolean>`

- **Default:** Accepts `true` or `false`.
- **JSON Schema:** `{ type = "boolean" }`
- **Failure:** `code = "invalid_type"`, `keyword = "type"`, `schemaPath = "#/type"`.

### `rime.literal<T>(expected: T) -> Schema<T>`

- **Default:** None; `expected` is required.
- **Allowed build-time values:** Strings, finite numbers, booleans, or `nil`.
- **Build-time errors:** Raises an error if `expected` is a table, function, `NaN`, `+inf`, or `-inf`.
- **JSON Schema:**
  - Non-nil values: `{ const = expected }`
  - `nil`: `{ type = "null" }` (Luau tables discard keys assigned `nil`, so `type = "null"` is emitted instead of `const`.)
- **Failure:** `code = "invalid_literal"`, `keyword = "const"` (or `"type"` for `nil`), `schemaPath = "#/const"` (or `"#/type"` for `nil`).

### `rime.enum<T>(allowed: { T }) -> Schema<T>`

- **Default:** None; `allowed` is required.
- **Allowed build-time values:** A non-empty array containing only strings, finite numbers, or booleans.
- **Build-time errors:** Raises an error on an empty list, non-table input, or any entry that is not a string, finite number, or boolean (including `NaN`, infinities, tables, or functions).
- **Defensive copy:** Copies `allowed` at build time so later edits to the caller's array have no effect on the schema or its `definition`.
- **JSON Schema:** `{ enum = { ... } }`
- **Failure:** `code = "invalid_enum_value"`, `keyword = "enum"`, `schemaPath = "#/enum"`.

### `rime.null() -> Schema<nil>`

- **Default:** Accepts only Luau `nil` (Luau has no dedicated JSON null value).
- **JSON Schema:** `{ type = "null" }`
- **Failure:** `code = "invalid_type"`, `keyword = "type"`, `schemaPath = "#/type"`.

### `rime.any() -> Schema<any>`

- **Default:** Accepts every value, typed as `any`.
- **JSON Schema:** `{}`
- **Behavior:** Never fails; deep-clones table values on `parse` and `safeParse`.

### `rime.unknown() -> Schema<unknown>`

- **Default:** Accepts every value, typed as `unknown`.
- **JSON Schema:** `{}`
- **Behavior:** Never fails; deep-clones table values on `parse` and `safeParse`.

### `rime.never() -> Schema<never>`

- **Default:** Rejects every value, typed as `never`.
- **JSON Schema:** `{ ["not"] = {} }`
- **Failure:** `code = "invalid_type"`, `keyword = "not"`, `schemaPath = "#/not"`.

## String Checks

`StringSchema` supports four chained check methods. Every method returns a new frozen `StringSchema`.

| Method | Signature | JSON Schema Keyword | Issue Code |
| --- | --- | --- | --- |
| `:min` | `(count: number) -> StringSchema` | `minLength` | `too_small` |
| `:max` | `(count: number) -> StringSchema` | `maxLength` | `too_big` |
| `:length` | `(exactCount: number) -> StringSchema` | `minLength` and `maxLength` | `too_small` / `too_big` |
| `:regex` | `(expression: string) -> StringSchema` | `pattern` or `allOf` | `invalid_string` |

### Length Bounds (`:min`, `:max`, `:length`)

- **Build-time validation:** `count` / `exactCount` must be a non-negative integer. Negative numbers, fractional numbers, `NaN`, infinities, and non-numeric values raise at build time.
- **Unicode codepoint counting:** String lengths are counted in UTF-8 codepoints (`utf8.len(value)`), matching JSON Schema character-length semantics, with an automatic fallback to byte length (`#value`) for invalid UTF-8 byte sequences.
- **Tightening in place:** Repeating `:min`, `:max`, or `:length` tightens the existing `minLength` (taking `math.max`) and/or `maxLength` (taking `math.min`) keywords directly on `definition` instead of creating `allOf`.

### Pattern Checks (`:regex`)

- **Single vs. multiple patterns:**
  - One `:regex(pattern)` rule sets `definition.pattern = pattern`, and failures report `schemaPath = "#/pattern"`.
  - Two or more chained `:regex(...)` rules move all patterns into `definition.allOf = { { pattern = p1 }, { pattern = p2 }, ... }`, and failures report zero-based JSON Pointer indices: `"#/allOf/0/pattern"`, `"#/allOf/1/pattern"`, etc.
- Patterns are compiled and validated at build time using Rime's portable ECMA-262 subset matcher. See [Regular Expression Subset](#regular-expression-subset).

## Number Checks

`NumberSchema` (returned by both `rime.number()` and `rime.integer()`) supports six chained check methods. Every method returns a new frozen `NumberSchema`.

| Method | Signature | JSON Schema Keyword | Issue Code |
| --- | --- | --- | --- |
| `:min` | `(bound: number) -> NumberSchema` | `minimum` (inclusive: `>=`) | `too_small` |
| `:max` | `(bound: number) -> NumberSchema` | `maximum` (inclusive: `<=`) | `too_big` |
| `:gt` | `(bound: number) -> NumberSchema` | `exclusiveMinimum` (strict: `>`) | `too_small` |
| `:lt` | `(bound: number) -> NumberSchema` | `exclusiveMaximum` (strict: `<`) | `too_big` |
| `:int` | `() -> NumberSchema` | Sets `type = "integer"` | `invalid_type` |
| `:multipleOf` | `(divisor: number) -> NumberSchema` | `multipleOf` or `allOf` | `not_multiple_of` |

### Range Bounds (`:min`, `:max`, `:gt`, `:lt`)

- **Build-time validation:** `bound` must be a finite number. `NaN`, `+inf`, `-inf`, and non-numbers raise at build time.
- **Tightening in place:** Repeating `:min`, `:max`, `:gt`, or `:lt` tightens the corresponding single keyword on `definition` (`math.max` for lower bounds, `math.min` for upper bounds).

### Integer Mode (`:int`)

- Switches `definition.type` from `"number"` to `"integer"` while keeping all existing bounds and `multipleOf` rules.
- Accepts finite whole numbers including `1.0` and rejects fractional numbers.

### Divisibility (`:multipleOf`)

- **Build-time validation:** `divisor` must be a finite number strictly greater than `0`. Zero, negative numbers, `NaN`, infinities, and non-numbers raise at build time.
- **Decimal precision:** Because binary floating-point remainder fails on common decimal steps (such as checking `0.3` against `0.1`), Rime scales decimal values and divisors to exact integers up to the 53-bit safe integer limit (`2^53 - 1`, `9007199254740991`) and performs integer modulo. For larger magnitudes, it falls back to checking whether `value / divisor` is within `1e-9` of the nearest integer.
- **Single vs. multiple divisors:**
  - One `:multipleOf(step)` rule sets `definition.multipleOf = step`, and failures report `schemaPath = "#/multipleOf"`.
  - Two or more chained `:multipleOf(...)` rules move all divisors into `definition.allOf = { { multipleOf = s1 }, { multipleOf = s2 }, ... }`, and failures report zero-based indices: `"#/allOf/0/multipleOf"`, `"#/allOf/1/multipleOf"`, etc.

## Regular Expression Subset

`StringSchema:regex` uses a built-in ECMA-262 subset parser, bytecode compiler, and memoized backtracking matcher rather than Luau string patterns.

### Matching Semantics

- **Encoding:** Matches over UTF-8 codepoints, falling back to raw bytes when the input string is not valid UTF-8.
- **Anchoring:** Searches for any matching substring unless bounded by `^` (start of string) or `$` (end of string).
- **Flags:** Regex flags (such as case-insensitive `/i` or multiline `/m`) are not supported; matching is always case-sensitive with single-line anchor semantics.
- **Dot (`.`):** Matches any codepoint except LF (`\n`), CR (`\r`), `U+2028` (Line Separator), and `U+2029` (Paragraph Separator).

### Supported Atoms

- Literal characters
- Wildcard dot `.`
- Character classes `[...]` with ranges (such as `[a-z0-9]`) and leading negation `[^...]`
- ASCII character-class shorthands, both standalone and inside `[...]`:
  - `\d`, `\D` (ASCII digits)
  - `\w`, `\W` (ASCII word characters)
  - `\s`, `\S` (ASCII whitespace)
- Whitespace escapes: `\n`, `\r`, `\t`, `\f`, `\v`
- Escaped special characters (e.g. `\.`, `\\`, `\[`, `\(`, `\+`, `\*`, `\?`, `\{`, `\|`, `\^`, `\$`, `\/`, `\-`)

### Supported Structure and Quantifiers

- Start (`^`) and end (`$`) anchors
- Capturing groups `(...)` and non-capturing groups `(?:...)`
- Alternation `|`, including empty branches (such as `a|` or `|b`)
- Greedy quantifiers: `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}`
- Lazy quantifiers: `*?`, `+?`, `??`, `{n}?`, `{n,}?`, `{n,m}?`

### Refused Constructs (Build-Time Errors by Name)

Unsupported ECMA-262 features are refused eagerly at build time with errors naming the construct:

- **Groups and assertions:**
  - Positive and negative lookahead (`(?=...)`, `(?!...)`)
  - Positive and negative lookbehind (`(?<=...)`, `(?<!...)`)
  - Named capturing groups (`(?<name>...)`)
  - Inline group modifiers (e.g. `(?i:...)`)
  - Word and non-word boundaries (`\b`, `\B`)
  - Quantified anchors (e.g. `^*`, `$+`)
- **Escapes and quantifiers:**
  - Numeric and named backreferences (`\1`, `\k<name>`)
  - Unicode property escapes (`\p{...}`, `\P{...}`)
  - Hex escapes (`\x..`)
  - Unicode escapes (`\u....`, `\u{...}`)
  - Control escapes (`\cA`)
  - Null or octal escapes (`\0`, `\01`)
  - Backspace inside character classes (`[\b]`)
  - Unknown letter escapes
  - Possessive quantifiers (`*+`, `++`, `?+`, `{n,m}+`)

### Malformed Syntax Errors (Build-Time)

Malformed patterns raise at build time, including:

- Non-string pattern arguments
- Unclosed groups or character classes
- Stray closing parentheses `)`
- Reversed character class ranges (e.g. `[z-a]`) or shorthand class ranges (e.g. `[\d-z]`)
- Unattached or stacked quantifiers (e.g. `*abc`, `a**`)
- Malformed or inverted brace counts (e.g. `{3,1}`, `{abc}`)
- Trailing backslash `\`

### Complexity and Backtracking Protection

- **Program size limit:** Compiled regex bytecode programs exceeding 50,000 instructions are rejected at build time.
- **Memoized execution:** Visited-state memoization prevents catastrophic backtracking on nested quantifiers and zero-width loops.

## Issues, Errors, and JSON Pointers

### Evaluation Order

- If the input fails the base type check (for example, passing a number to `rime.string()`, or passing `NaN` / `inf` / a string to `rime.number()`), validation stops immediately and returns a single `invalid_type` issue.
- Once the base type matches, every attached constraint runs and all failures are collected and returned together.

### `Issue` Structure

Every validation failure is represented as an `Issue` table:

```luau
export type PathSegment = string | number

export type IssueCode =
	"invalid_type"
	| "too_small"
	| "too_big"
	| "invalid_string"
	| "not_multiple_of"
	| "invalid_literal"
	| "invalid_enum_value"

export type Issue = {
	path: { PathSegment },
	code: IssueCode,
	keyword: string,
	schemaPath: string,
	message: string,
}
```

- `path`: Array of path segments from the root to the failing value (`{}` at the root).
- `code`: Zod-style machine-readable issue code.
- `keyword`: The JSON Schema keyword that failed (e.g. `"type"`, `"minLength"`, `"maxLength"`, `"pattern"`, `"minimum"`, `"maximum"`, `"exclusiveMinimum"`, `"exclusiveMaximum"`, `"multipleOf"`, `"const"`, `"enum"`, `"not"`).
- `schemaPath`: RFC 6901 JSON Pointer fragment anchored at `#` pointing to the failing keyword in `schema.definition`. Every `~` in a pointer token is escaped as `~0`, and every `/` is escaped as `~1`. Multi-rule `allOf` entries use zero-based indices (for example `#/allOf/0/pattern`).
- `message`: Plain English sentence naming the target and violated rule (for example `"Value must be at least 3 characters."`).

### `ParseError` (`RimeError`)

When `Schema:parse` fails, it raises a `ParseError` table:

```luau
export type ParseError = {
	name: string, -- "RimeError"
	issues: { Issue },
	message: string, -- All issue messages joined with single spaces
}
```

`ParseError` has a `__tostring` metamethod returning `self.message`, so unhandled errors and logs display a readable message while `pcall` handlers can inspect `err.name` and `err.issues`.

### `SafeParseResult<T>`

```luau
export type SafeParseSuccess<T> = {
	success: true,
	data: T,
}

export type SafeParseFailure = {
	success: false,
	issues: { Issue },
}

export type SafeParseResult<T> = SafeParseSuccess<T> | SafeParseFailure
```

## Exported Luau Types

The `rime` module exports all twelve types directly:

- `Issue`
- `IssueCode`
- `JsonSchema`
- `LiteralValue`
- `NumberSchema`
- `ParseError`
- `PathSegment`
- `SafeParseFailure`
- `SafeParseResult<T>`
- `SafeParseSuccess<T>`
- `Schema<T>`
- `StringSchema`

## Known Limitations (0.1.0)

- **No composite schemas yet:** Arrays, objects, unions, optional/nullable wrappers, and defaults are not part of 0.1.0. Because only root schemas exist, `issue.path` is always `{}` in 0.1.0 (path formatting already supports nested string keys and numeric indices for future composite schemas).
- **No external JSON Schema I/O or test-suite runner:** Importing external JSON Schema documents, exporting definitions to files, and running conformance checks against the official JSON Schema Test Suite are out of scope for 0.1.0.
- **No custom refinements, transforms, formats, or custom messages:** `refine`, `transform`, built-in string formats (such as email or UUID), and user-defined error messages are not yet implemented.
- **No regex flags:** Patterns always match case-sensitively with single-line `^`/`$` semantics.
- **No `nil` in `rime.enum`:** Because Luau array iteration stops at `nil` holes, `rime.enum` only accepts strings, finite numbers, and booleans.
- **`nil` literals emit `type = "null"`:** Because Luau tables cannot store `nil` under a key, `rime.literal(nil).definition` is `{ type = "null" }` rather than `{ const = nil }`.
