# Rime API Reference

Rime 0.1.0 is a zero-dependency Luau schema validation library modeled on Zod that provides compile-time Luau type inference via `rime.Infer`, maintains a frozen JSON Schema 2020-12 definition table on every schema, and provides `rime.fromJsonSchema` to compile decoded JSON Schema Draft 2020-12 documents into frozen validators.

The core library uses only standard Luau primitives without host-specific imports or Roblox globals, so it runs identically on Roblox, Lune, and Lute. Core `rime/rime` and the companion packages `rime/rime_fs` (`0.1.0`) and `rime/rime_types` (`0.1.0`) all pass strict Luau type checking under Luau's v2 type solver with zero type errors and zero lint warnings. Static type analysis requires the v2 type solver, because Luau's legacy type solver produces extensive false-positive diagnostics on read-only table properties and cannot evaluate the compile-time type computations behind `rime.Infer`. Filesystem and canonical JSON operations for Lune and Lute are shipped separately in `rime/rime_fs` so Roblox consumers depending on core Rime never pull in incompatible runtime modules, while `rime/rime_types` provides pure Luau type generation from decoded JSON Schema 2020-12 documents with no runtime or core dependencies.

## Package Metadata

### Core Library (`rime/rime`)

- **Scope / Name:** `rime/rime`
- **Version:** `0.1.0`
- **License:** MIT
- **Target:** Pure Luau (`luau`)
- **Dependencies:** None

### Companion Package (`rime/rime_fs`)

- **Scope / Name:** `rime/rime_fs` (`rime_fs` under the `rime` pesde scope)
- **Version:** `0.1.0`
- **Runtimes:** Lune and Lute only
- **Dependencies:** `rime/rime` (`^0.1.0`)

### Companion Package (`rime/rime_types`)

- **Scope / Name:** `rime/rime_types` (`rime_types` under the `rime` pesde scope)
- **Version:** `0.1.0`
- **License:** MIT
- **Target:** Pure Luau (`luau`)
- **Dependencies:** None

## Immutability and Value Cloning

- The root `rime` module table, every schema object, and every `schema.definition` table (including nested arrays and objects) are deeply frozen (`table.freeze`) at construction time.
- Every chained check, object mode, or wrapper method (`:min`, `:max`, `:length`, `:regex`, `:gt`, `:lt`, `:int`, `:multipleOf`, `:strict`, `:loose`, `:nonempty`, `:optional`, `:nullable`, `:default`) returns a fresh frozen schema without modifying the original schema. Base schemas can be shared and extended safely.
- Shape tables passed to `rime.object`, option lists passed to `rime.union` and `rime.enum`, fallback values passed to `:default`, and schema documents passed to `rime.fromJsonSchema` (including `options.documents`) are copied or deep-cloned at construction/load time so later caller edits never affect the schema, its `definition`, or validation behavior.
- When `parse` or `safeParse` succeeds, Rime always produces fresh tables (deep-cloning table values with cycle preservation, unknown keys in `:loose()` mode, tables returned from `rime.fromJsonSchema` validators, and `:default(...)` values on every `nil` parse) so mutating validated output never alters caller-owned inputs or leaks across parse calls.
- `check` validates and returns issues only; it never mutates inputs or inserts default values.

## Schema Interface

Every schema exposes the following read-only property and methods:

| Member | Signature | Description |
| --- | --- | --- |
| `Schema.definition` | `read JsonSchema` | Frozen JSON Schema 2020-12 table built eagerly from the schema's rules. |
| `Schema:parse` | `(input: unknown) -> T` | Validates `input`. Returns the validated value (producing fresh tables without mutating inputs) or raises a `RimeError` table carrying all issues. |
| `Schema:safeParse` | `(input: unknown) -> SafeParseResult<T>` | Validates `input` without throwing. Returns `{ success = true, data = T }` on success, or `{ success = false, issues = { Issue } }` on failure. |
| `Schema:check` | `(input: unknown) -> { Issue }` | Validates `input` and returns `{}` when valid or the full list of `Issue` records when invalid. Never mutates inputs or inserts defaults. |
| `Schema:optional` | `() -> WrappedSchema<T?>` | Returns a fresh schema that accepts `nil` and excludes the field from an enclosing object's `required` list. |
| `Schema:nullable` | `() -> WrappedSchema<T?>` | Returns a fresh schema that accepts `nil` via an `anyOf` null branch while staying required in objects unless also optional or defaulted. |
| `Schema:default` | `(defaultValue: T) -> Schema<T>` | Returns a fresh schema that supplies a fresh deep clone of `defaultValue` on `nil`, excludes the field from `required`, and sets `definition.default`. |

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
- **Static typing:** Unannotated string or boolean arguments widen to `string` or `boolean` unless explicitly asserted with a singleton type (for example, `rime.literal("admin" :: "admin")` or `rime.literal(true :: true)`). Numeric literals always resolve to `number` because Luau lacks numeric singleton types.
- **JSON Schema:**
  - Non-nil values: `{ const = expected }`
  - `nil`: `{ type = "null" }` (Luau tables discard keys assigned `nil`, so `type = "null"` is emitted instead of `const`.)
- **Failure:** `code = "invalid_literal"`, `keyword = "const"` (or `"type"` for `nil`), `schemaPath = "#/const"` (or `"#/type"` for `nil`).

### `rime.enum<T>(allowed: { T }) -> Schema<T>`

- **Default:** None; `allowed` is required.
- **Allowed build-time values:** A non-empty array containing only strings, finite numbers, or booleans.
- **Build-time errors:** Raises an error on an empty list, non-table input, or any entry that is not a string, finite number, or boolean (including `NaN`, infinities, tables, or functions).
- **Static typing:** Unannotated string or boolean lists widen to `string` or `boolean` unless annotated with a union of singleton types (for example, `rime.enum({ "open", "closed" } :: { "open" | "closed" })`). Numeric entries always resolve to `number`.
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
- **Decimal precision:** Because binary floating-point remainder fails on common decimal steps (such as checking `0.3` against `0.1`), Rime scales decimal values and divisors to exact integers up to the 53-bit safe integer limit (`2^53 - 1`, `9007199254740991`) and performs integer modulo. For larger magnitudes, it falls back to checking whether `value / divisor` is within `1e-9` of the nearest integer. Non-finite division overflows and tiny non-zero inputs whose quotient rounds to zero are rejected. Numeric validation remains bounded by Luau's IEEE 754 double-precision representation.
- **Single vs. multiple divisors:**
  - One `:multipleOf(step)` rule sets `definition.multipleOf = step`, and failures report `schemaPath = "#/multipleOf"`.
  - Two or more chained `:multipleOf(...)` rules move all divisors into `definition.allOf = { { multipleOf = s1 }, { multipleOf = s2 }, ... }`, and failures report zero-based indices: `"#/allOf/0/multipleOf"`, `"#/allOf/1/multipleOf"`, etc.

## Structural Schemas

### Table Classification

Luau uses a single `table` type for both dictionaries and arrays. Rime inspects all keys of an input table to classify it predictably:

- **Empty tables (`{}`)** satisfy both `rime.object(...)` and `rime.array(...)` base type checks.
- **Objects (`rime.object`)** require string-keyed tables and reject non-empty arrays and mixed tables.
- **Arrays (`rime.array`)** require contiguous 1-based integer sequences without gaps (`1..n`) and reject non-index keys, zero-based indices, mixed tables, and sparse tables with missing indices (which report a contiguity error rather than silently truncating at a `nil` hole).

### `rime.object(shape) -> ObjectSchema<InferredShape>`

Validates string-keyed tables against a fixed dictionary of property schemas.

- **Default mode:** Strip mode. Unknown keys are dropped from the parsed output table without mutating the input, and `additionalProperties` is omitted from `definition`.
- **Build-time validation:** Rejects non-table `shape`, non-string field keys, and entries lacking `definition`, `parse`, `safeParse`, and `check` members.
- **Defensive copy:** Copies `shape` at build time so later edits to the caller's table have no effect on the schema or its `definition`.
- **Table validation:** Accepts string-keyed tables (and `{}`). Rejects non-tables, non-empty arrays, and mixed tables immediately with `code = "invalid_type"`, `keyword = "type"`, `schemaPath = "#/type"`.
- **Missing required keys:** Every field in `shape` is required unless its schema is wrapped with `:optional()` or `:default(...)` (including when combined with `:nullable()`). A bare `:nullable()` field stays required and rejects missing/`nil` keys. Missing required keys report `code = "invalid_type"` under `keyword = "required"`.
- **JSON Schema:**
  - Emits `type = "object"` and `properties = { ... }`.
  - Emits `required = { ... }` sorted lexicographically when at least one field is required; omits `required` when empty.
  - Emits `additionalProperties = false` in `:strict()` mode; omits `additionalProperties` in strip (default) and `:loose()` modes.
- **Nested paths and escaping:** Issues from nested property schemas carry the property name in `issue.path` and prefix `schemaPath` with `/properties/<escapedName>`. Property names containing `~` or `/` are RFC 6901 escaped (`~0` and `~1`).
- **Static typing:** `ObjectSchema<T = any>` is generic over its inferred table shape, preserving nested objects, optional keys, defaulted keys, and empty tables. Passing non-schema values in `shape` triggers a compile-time type error, while an `any`-typed shape falls back to a dynamic type. Property schemas inside `shape` expect table, union, `any`, or `never` schema types.

#### Object Modes

| Method | Signature | Behavior | JSON Schema |
| --- | --- | --- | --- |
| `ObjectSchema:strict` | `(self) -> ObjectSchema<T>` | Rejects unexpected keys with `code = "unrecognized_keys"` issues sorted lexicographically by key name, retaining the inferred shape `T`. | Sets `additionalProperties = false` |
| `ObjectSchema:loose` | `(self) -> LooseObjectSchema<InferredShapeWithExtraKeys>` | Retains unknown keys on `parse` / `safeParse` by deep-cloning their values into the returned table, preserving known property types alongside a string-indexed map for extra entries. | Omits `additionalProperties` |
| `LooseObjectSchema:strict` | `(self) -> LooseObjectSchema<T>` | Rejects unexpected keys at runtime with `code = "unrecognized_keys"`, while preserving `LooseObjectSchema<T>` statically instead of dropping the extra-key indexer. | Sets `additionalProperties = false` |
| `LooseObjectSchema:loose` | `(self) -> LooseObjectSchema<T>` | Retains unknown keys on `parse` / `safeParse` and returns a fresh frozen `LooseObjectSchema<T>`. | Omits `additionalProperties` |

Both `:strict()` and `:loose()` return a fresh frozen schema without modifying the original schema.

### `rime.array(item) -> ArraySchema<InferredItem>`

Validates contiguous 1-based arrays whose elements match `item`.

- **Default:** Unbounded length (`minItems` and `maxItems` omitted from `definition`).
- **Build-time validation:** Rejects non-schema `item` values (values lacking `definition`, `parse`, `safeParse`, and `check`).
- **Table validation:** Accepts contiguous 1-based integer-indexed tables without gaps (and `{}`). Rejects non-tables, non-index keys, zero-based indices, mixed tables, and sparse tables with missing indices (sparse tables report a contiguity error).
- **JSON Schema:** `{ type = "array", items = item.definition }`, plus `minItems` and/or `maxItems` when length bounds are attached.
- **Nested paths:** Issues from failing elements carry the 1-based element index in `issue.path` and prefix `schemaPath` with `/items`.
- **Output:** `parse` and `safeParse` return a fresh array of parsed element values without mutating the input table.
- **Static typing:** Propagates the inferred element type automatically into `ArraySchema<InferredItem>`, preserving `{ InferredItem }` across chained length bounds (`:min`, `:max`, `:length`, `:nonempty`). Passing a non-schema value triggers a compile-time type error.

#### Array Checks

`ArraySchema<T>` supports four chained length methods. Every method returns a new frozen `ArraySchema<T>`.

| Method | Signature | JSON Schema Keyword | Description |
| --- | --- | --- | --- |
| `:min` | `(count: number) -> ArraySchema<T>` | `minItems` | Tightens `minItems` via `math.max` with any existing minimum. |
| `:max` | `(count: number) -> ArraySchema<T>` | `maxItems` | Tightens `maxItems` via `math.min` with any existing maximum. |
| `:length` | `(exact: number) -> ArraySchema<T>` | `minItems` and `maxItems` | Tightens both `minItems` and `maxItems` to `exact`. |
| `:nonempty` | `() -> ArraySchema<T>` | `minItems` | Tightens `minItems` to at least `1`. |

- **Build-time validation:** `min`, `max`, and `length` reject non-numbers, `NaN`, `+inf`, `-inf`, negative values, and fractional numbers.
- **Tightening only:** Chaining `:min`, `:max`, `:length`, or `:nonempty` only tightens bounds (taking the higher minimum and lower maximum) and never relaxes an earlier constraint. Contradictory bounds (such as `:min(5):max(2)` or conflicting `:length(...)` calls) are accepted at construction and produce an unsatisfiable schema.

### `rime.union(options) -> Schema<InferredBranchUnion>`

Validates a value against an ordered list of candidate schemas.

- **Default:** None; requires a non-empty contiguous list of schemas.
- **Build-time validation:** Rejects non-tables, empty tables, sparse or non-integer-indexed lists, and non-schema entries.
- **Matching semantics:** Tests options in declaration order and returns the earliest matching branch's parsed output (including any stripping, cloning, or defaults produced by that branch).
- **Failure semantics:** When every option fails, emits a single issue with `code = "invalid_union"`, `keyword = "anyOf"`, and `schemaPath = "#/anyOf"` (rebased when nested). The issue's `errors` field contains one `Issue` array per branch in declaration order, with each branch's `schemaPath` using 0-based `anyOf` indices (`#/anyOf/0/...`, `#/anyOf/1/...`). When a union is nested inside objects, arrays, or other unions, both top-level and per-branch `path` and `schemaPath` values are recursively rebased.
- **JSON Schema:** `{ anyOf = { option1.definition, option2.definition, ... } }`
- **Static typing:** Propagates branch output types automatically into a static Luau union (`Schema<InferredBranchUnion>`), supporting discriminated object unions. Passing non-schema values triggers a compile-time type error, passing an empty table yields `never` statically (and throws at runtime), and an `any`-typed option list falls back to a dynamic type. Option lists expect table, union, `any`, or `never` schema types.

### `rime.record(key, value) -> Schema<{ [string]: T }>`

Validates a table used as a map: every key must match `key`, a string schema, and every value must match `value`.

- **Build-time validation:** `key` must be a string schema; anything else is an error.
- **JSON Schema:** `{ type = "object", propertyNames = key.definition, additionalProperties = value.definition }`. A `:regex` on the key schema becomes `propertyNames`'s `pattern`.

### `rime.discriminatedUnion(key, options) -> Schema<InferredBranchUnion>`

Validates a value against the one option whose `key` field matches, like Zod's `z.discriminatedUnion`. Each option must be an object schema with a `rime.literal` at `key`.

- **Matching:** the value's `key` field picks the option, and only that option is checked, so its issues are the only ones reported.
- **Failure:** a missing or unknown discriminator is a single `invalid_union` issue (keyword `oneOf`) naming the allowed values.
- **Build-time validation:** an option that is not an object schema, or has no literal at `key`, is an error naming the option.
- **JSON Schema:** `{ oneOf = { option1.definition, ... } }`, each option's discriminator emitted as `const`.

### `rime.tuple(items, rest?) -> Schema`

Validates a fixed-length array whose entries match `items` in order. With `rest`, any further entries must match `rest`; without it, extra entries are rejected.

- **JSON Schema:** `{ type = "array", prefixItems = { ... }, items = rest.definition }`, or `items = false` without `rest`.

### Annotations with `x-`

`schema:annotate(key, value)` adds an annotation to a schema's definition and returns a new schema. `key` must start with `x-` (the convention OpenAPI uses for extensions); any other key is an error. Annotations never affect validation, and they are emitted unchanged.

`rime.fromJsonSchema` accepts any keyword starting with `x-` as an annotation in the same way. Every other unknown keyword is still refused by name.

## Universal Wrappers

Every schema (primitive, structural, or already wrapped) exposes `:optional()`, `:nullable()`, and `:default(defaultValue)`. Each method returns a fresh frozen schema without mutating the original.

### `Schema:optional() -> WrappedSchema<T?>`

- **Behavior:** Accepts `nil` (returning `nil`) and delegates non-`nil` inputs to the inner schema.
- **Object requiredness:** Excludes the wrapped field from an enclosing `rime.object`'s `required` list. Missing-key allowance is tracked internally without adding non-standard flags to the schema or its `definition`.
- **JSON Schema:** Preserves the inner schema's `definition`.

### `Schema:nullable() -> WrappedSchema<T?>`

- **Behavior:** Accepts `nil` (returning `nil`) and delegates non-`nil` inputs to the inner schema.
- **Static typing:** Resolves to an optional type (`T?`), because Luau does not distinguish a separate `null` type from `nil`.
- **JSON Schema:** Emits `{ anyOf = { inner.definition, { type = "null" } } }`. Validation failures on non-`nil` values report `schemaPath` pointers aligned under branch `0` (`#/anyOf/0/...`).
- **Object requiredness:** Inherits missing-key allowance from the inner schema. A bare `:nullable()` field stays in an enclosing object's `required` list and rejects absent/`nil` keys (because Luau tables cannot distinguish a missing key from a key assigned `nil`). Combining `:nullable()` with `:optional()` or `:default(...)` omits the field from `required`.

### `Schema:default(defaultValue: T) -> Schema<T>`

- **Behavior:** When input is `nil`, `parse` and `safeParse` return a fresh deep clone of `defaultValue`. Only `nil` triggers the default; `false`, `0`, `""`, and `{}` are validated normally against the inner schema.
- **Static typing:** On a base schema, yields the inner value type `T`. Chaining `:default(...)` after `:optional()` or `:nullable()` keeps the inferred type optional (`T?`) rather than narrowing away `nil`.
- **Immutability and isolation:** `defaultValue` is deep-cloned both at construction time and on every `nil` parse so caller mutations never leak into `definition` or across separate parse calls.
- **Object requiredness:** Excludes the wrapped field from an enclosing `rime.object`'s `required` list.
- **JSON Schema:** Copies the inner `definition` and sets `definition.default` to the frozen deep clone of `defaultValue`.
- **`check` behavior:** `check` never mutates inputs or inserts default values.
- **Validation note:** `defaultValue` is not validated against the inner schema at construction or parse time.

### Wrapper Chaining Order

- **`schema:optional():default(value)`:** The outer `:default(value)` runs first, so missing keys or `nil` inputs parse to a fresh deep clone of `value`. Statically, the inferred type stays optional (`T?`).
- **`schema:nullable():default(value)`:** The outer `:default(value)` runs first on `nil` at runtime, while statically the inferred type stays optional (`T?`).
- **`schema:default(value):optional()`:** The outer `:optional()` short-circuits first on `nil`, so missing keys or `nil` inputs parse to `nil`, even though `definition.default` remains in the emitted JSON Schema metadata.
- **`schema:optional():nullable()` and `schema:nullable():optional()`:** Both omit the field from an enclosing object's `required` list because `:nullable()` inherits missing-key allowance from its inner schema.

## Static Type Inference (`rime.Infer`)

`rime.Infer<SchemaType>` extracts the parsed Luau value type from any constructed Rime schema at compile time, eliminating duplicate manual type declarations without changing runtime validation or value APIs.

### Prerequisites

- **Luau v2 type solver:** Compile-time inference depends on Luau's second-generation type solver. Earlier solver implementations cannot evaluate the underlying type computations.
- **Builder schemas only:** `rime.Infer` works on schemas constructed statically with Rime's builders. Schemas compiled dynamically at runtime with `rime.fromJsonSchema` have static type `Schema<any>` and cannot be inferred statically; use `rime/rime_types` to generate static Luau types from JSON Schema documents.

### Usage Example

```luau
--!strict

local rime = require("@pkg/rime")

local roleSchema = rime.enum({ "admin", "member" } :: { "admin" | "member" })

local accountSchema = rime.object({
	id = rime.integer(),
	role = roleSchema,
	tags = rime.array(rime.string()):nonempty():default({ "new" }),
	nickname = rime.string():optional(),
	meta = rime.object({
		verified = rime.boolean(),
	}):loose(),
})

type Account = rime.Infer<typeof(accountSchema)>

local messageSchema = rime.union({
	rime.object({
		kind = rime.literal("text" :: "text"),
		body = rime.string(),
	}),
	rime.object({
		kind = rime.literal("ping" :: "ping"),
		seq = rime.integer(),
	}),
})

type Message = rime.Infer<typeof(messageSchema)>
-- { kind: "text", body: string } | { kind: "ping", seq: number }
```

### Inferred Type Mapping

| Builder / Modifier | Inferred Output Type | Notes |
| --- | --- | --- |
| `rime.string()` (with checks) | `string` | Chained length and regex checks preserve `string`. |
| `rime.number()`, `rime.integer()` (with checks) | `number` | Both resolve to `number`. |
| `rime.boolean()` | `boolean` | Exact boolean type. |
| `rime.null()` | `nil` | Luau has no separate `null` type. |
| `rime.any()`, `rime.unknown()`, `rime.never()` | `any`, `unknown`, `never` | Preserved directly. |
| `rime.literal(expected)` | `T` | Assert string or boolean singletons explicitly (for example `"ok" :: "ok"`); numeric literals resolve to `number`. |
| `rime.enum(allowed)` | `T` | Annotate string or boolean lists with singleton unions (for example `{ "a", "b" } :: { "a" | "b" }`); numeric entries resolve to `number`. |
| `rime.array(item)` (with bounds) | `{ InferredItem }` | Preserved across `:min`, `:max`, `:length`, and `:nonempty`. |
| `rime.object(shape)` | Inferred table shape | Preserves nested objects, optional keys, defaulted keys, and empty tables. |
| `ObjectSchema:strict()` | Same inferred table shape | Returns `ObjectSchema<T>`. |
| `ObjectSchema:loose()` | Inferred shape with extra-key indexer | Returns `LooseObjectSchema<...>` preserving known property types alongside a string-indexed map for extra entries. |
| `rime.union(options)` | Union of branch output types | Supports discriminated object unions. |
| `:optional()`, `:nullable()` | `T?` | Both yield optional types allowing `nil`. |
| `:default(value)` on a base schema | `T` | Yields the inner value type on base schemas; stays optional when chained after `:optional()` or `:nullable()`. |

### Static Rules and Edge Cases

- **Zero runtime overhead:** `rime.Infer` extracts value types from each schema's `parse` return signature without adding phantom properties or runtime metadata, keeping runtime validation, cloning, error records, and JSON Schema output untouched.
- **Compile-time errors on invalid inputs:** Passing a non-schema type into `rime.Infer`, or non-schema values into `rime.object`, `rime.array`, or `rime.union`, triggers a compile-time type error.
- **Default generic type parameter:** `ObjectSchema<T = any>` and `LooseObjectSchema<T = any>` default their type parameter to `any`, preserving compatibility for unparameterized annotations while keeping loose mode separate.
- **Empty unions and `any` fallbacks:** Passing an empty table to `rime.union` yields `never` statically (and raises an error at runtime). Passing an `any`-typed shape table to `rime.object` or an `any`-typed option list to `rime.union` falls back to dynamic types.
- **Intersection schema types:** Top-level `rime.Infer` supports intersection schema types, while object property shapes and union option lists expect table, union, `any`, or `never` schema types.
- **Loose-to-strict chaining:** Calling `:strict()` on an already loose object schema (`LooseObjectSchema<T>`) enforces strict validation at runtime while preserving `LooseObjectSchema<T>` statically instead of dropping the extra-key indexer.
- **Default after optional or nullable:** Chaining `:default(...)` after `:optional()` or `:nullable()` preserves the optional value type (`T?`) statically rather than narrowing away `nil`, avoiding cyclic generic expansion across base and wrapped schema types under Luau's v2 solver.

### Verification

Static type inference is verified under both Lune and Lute against accepted assignments and rejected negative cases. Intentional type failures live in standalone per-builder fixture files outside normal Luau source scanning so regular workspace type checks stay clean, while the automated test suite invokes the Luau v2 analyzer CLI through Lune or Lute process APIs to assert each expected diagnostic. Core `rime/rime` stays free of host process calls and preserves its runtime semantics and portability across Roblox, Lune, and Lute.

## Loading JSON Schema 2020-12

### `rime.fromJsonSchema(document: JsonSchemaDocument, options: FromJsonSchemaOptions?) -> Schema<any>`

Compiles an already-decoded JSON Schema Draft 2020-12 table (`JsonSchema`) or boolean (`true` / `false`) into a frozen `Schema<any>`.

- **Input scope:** Accepts only already-decoded Luau tables or booleans. For loading JSON Schema 2020-12 files from disk, canonical JSON serialization, writing schema files, and byte-level drift checking on Lune and Lute, see [Companion Package: `rime/rime_fs`](#companion-package-rimerime_fs).
- **Options default:** `options` defaults to `nil` (no external schema documents registered). When provided, only the optional read-only `documents` field (`read documents: ({ JsonSchema } | { [string]: JsonSchemaDocument })?`, defaulting to `nil`) is permitted. Because `documents` is read-only and covariant under Luau's v2 type solver, callers can pass either a schema array or a string-keyed document map directly, and strict type checking prevents mutating the field.
- **Normalized definitions:** Boolean root schemas expose a normalized frozen table on `schema.definition`: `{}` for `true` and `{ ["not"] = {} }` for `false`.
- **Immutability and cloning:** Mutating caller inputs after loading does not affect validation, and `parse` / `safeParse` deep-clone returned tables.
- **Round-trip fidelity:** Every Rime builder schema's `.definition` round-trips through `rime.fromJsonSchema` with matching acceptance behavior.

```luau
--!strict

local rime = require("@pkg/rime")

local nodeSchema = rime.fromJsonSchema({
	["$id"] = "https://example.com/schemas/tree.json",
	["$defs"] = {
		label = { type = "string", minLength = 1 },
	},
	type = "object",
	properties = {
		label = { ["$ref"] = "#/$defs/label" },
		meta = { ["$ref"] = "meta.json" },
		children = {
			type = "array",
			items = { ["$ref"] = "#" },
		},
	},
	required = { "label" },
	additionalProperties = false,
}, {
	documents = {
		{
			["$id"] = "https://example.com/schemas/meta.json",
			type = "object",
			propertyNames = { pattern = "^[a-z_]+$" },
			additionalProperties = { type = { "string", "number", "boolean" } },
		},
	},
})

local result = nodeSchema:safeParse({
	label = "root",
	meta = { owner = "core" },
	children = { { label = "leaf" } },
})
```

### Supported Keywords and Validation Semantics

| Category | Keywords | Semantics |
| --- | --- | --- |
| Boolean schemas | `true`, `false` | `true` accepts every value (`definition = {}`); `false` rejects every value (`definition = { ["not"] = {} }`). |
| Types and equality | `type`, `const`, `enum` | `type` supports a single type name or a list of type names using Rime's Luau table classification (`{}` satisfies both `"object"` and `"array"`, non-empty objects require string-only keys, arrays require contiguous 1-based positive integer keys with no gaps) and finite-only numeric rules. `const` and `enum` use cycle-safe deep structural equality with numeric equivalence (integer and float forms of the same number compare equal, and nested tables match by content). Non-finite numbers (`NaN`, `+inf`, `-inf`) are rejected as schema parameters and runtime values. |
| Strings | `minLength`, `maxLength`, `pattern` | Lengths count UTF-8 codepoints (falling back to byte length on invalid UTF-8). `pattern` uses Rime's pure-Luau ECMA-262 regex subset and is compiled eagerly at load time. |
| Numbers | `minimum`, `maximum`, `exclusiveMinimum`, `exclusiveMaximum`, `multipleOf` | Finite numeric bounds and divisibility. `multipleOf` uses power-of-ten integer scaling within exact 53-bit integer limits and falls back to a `1e-9` quotient tolerance for very large scaled values, rejecting non-finite division overflows and tiny non-zero inputs whose quotient rounds to zero. Non-finite parameters are rejected at load time. |
| Objects | `properties`, `patternProperties`, `additionalProperties`, `propertyNames`, `required`, `minProperties`, `maxProperties` | `patternProperties` keys are compiled eagerly using Rime's regex subset. `additionalProperties` evaluates only keys absent from `properties` and unmatched by `patternProperties`. Object keys, `properties`, and `patternProperties` are traversed in lexicographical order for deterministic error and issue ordering. |
| Arrays | `prefixItems`, `items`, `minItems`, `maxItems`, `uniqueItems`, `contains` | `prefixItems` validates tuple prefix elements; `items` evaluates only elements past `prefixItems`. `uniqueItems` uses cycle-safe deep structural equality with numeric equivalence (`code = "not_unique"`). `contains` reports `code = "invalid_contains"` when no element matches. |
| Combinators and conditionals | `allOf`, `anyOf`, `oneOf`, `not`, `if`, `then`, `else` | `then` and `else` have no effect when `if` is omitted. `not` reports `code = "invalid_not"` when the subschema matches. When `oneOf` matches zero subschemas, it emits `invalid_union` with per-branch `errors`; when it matches more than one subschema, the issue message includes every matching branch location. |
| References and resources | `$ref`, `$defs`, `$id` | Sibling keywords are evaluated alongside `$ref` per Draft 2020-12 semantics. `$defs` entries are traversed in lexicographical order at load time. |
| Annotations (passive) | `$comment`, `default`, `deprecated`, `description`, `examples`, `readOnly`, `title`, `writeOnly` | Shape-checked at load time (including rejecting non-finite numbers), but never alter parsed outputs or cause validation failures. |

### References, External Documents, and Recursion

- **External documents (`options.documents`):** Only the `documents` key is permitted in `options`. `options.documents` accepts either:
  - a list of plain schema objects (`{ JsonSchema }`), where every entry must define a unique non-empty string `$id` containing no `#` fragment; or
  - a table mapping retrieval URI strings to plain schema objects or booleans (`{ [string]: JsonSchemaDocument }`), where every key must be a non-empty URI string without a `#` fragment and every value must be a boolean or plain schema object. Mapped entries register under their resolved `$id` (or their retrieval URI if `$id` is absent) and alias the retrieval URI when it differs from the resolved `$id`, allowing `$ref` to resolve through either address.
  Duplicate `$id`, URI, or alias bindings pointing to distinct schema roots across the root schema, embedded sub-resources, or external documents raise a load-time schema error.
- **URI and JSON Pointer resolution:** Relative and absolute URI references are resolved in pure Luau per RFC 3986, and JSON Pointer fragments are resolved per RFC 6901 with percent-decoding, tilde unescaping (`~0`, `~1`), and zero-based array lookup.
- **Fragment rules:** Reference fragments must be empty (no fragment or `#`) or slash-prefixed JSON Pointers (`#/...`). Plain-name fragments (fragments not starting with `/`) fail at load time naming `$anchor` and the `$ref` pointer. Missing targets and references resolving to non-schema values throw at load time citing the offending JSON Pointer.
- **Metaschema `$vocabulary` checks:** Loading a schema whose `$schema` targets a registered metaschema declaring `$vocabulary` fails at load time, naming `$vocabulary` and the `$schema` pointer.
- **Recursive definitions:** Root, embedded, and external schema resources are pre-scanned into a URI-and-table registry and compiled with placeholder node caching before descending into children or following references. Self-referential, root-referential, and mutually recursive cross-document schemas load eagerly without infinite recursion while still validating every reachable keyword and target at load time.
- **Cyclic runtime guard:** Active compiled nodes are tracked by current value path depth during validation. Circular reference chains that re-enter the same compiled node without descending to a deeper value path short-circuit without issues rather than overflowing the call stack, while recursive traversal into nested object fields and array elements validates normally.

### Load-Time Errors and Refused Keywords

Malformed or unsupported schemas throw at load time citing the offending JSON Pointer (and keyword where applicable):

- **Fixed Draft 2020-12 allowlist:** Keywords starting with `x-` load as annotations. Other unknown keywords and the following 14 deferred Draft 2020-12 keywords fail at load time naming the keyword and pointer: `$anchor`, `$dynamicAnchor`, `$dynamicRef`, `$vocabulary`, `contentEncoding`, `contentMediaType`, `contentSchema`, `dependentRequired`, `dependentSchemas`, `format`, `maxContains`, `minContains`, `unevaluatedItems`, and `unevaluatedProperties`.
- **Contextual refusals:** Plain-name `$ref` fragments fail at load time naming `$anchor` and the `$ref` pointer, and schemas whose `$schema` targets a registered metaschema declaring `$vocabulary` fail at load time naming `$vocabulary` and the `$schema` pointer.
- **Eager checks:** Unsupported regex syntax (such as lookarounds or Unicode property escapes) in `pattern` or `patternProperties`, non-finite numeric parameters (in numeric keywords, `const`, `enum`, or annotations), invalid `options` keys, malformed `options.documents` entries, duplicate `$id` / URI / alias bindings pointing to distinct schema roots, and invalid or unresolved `$ref` targets all throw during loading.

## Regular Expression Subset

`StringSchema:regex` as well as `pattern` and `patternProperties` in `rime.fromJsonSchema` use a built-in ECMA-262 subset parser, bytecode compiler, and memoized backtracking matcher rather than Luau string patterns.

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
	| "unrecognized_keys"
	| "invalid_union"
	| "not_unique"
	| "invalid_contains"
	| "invalid_not"

export type Issue = {
	path: { PathSegment },
	code: IssueCode,
	keyword: string,
	schemaPath: string,
	message: string,
	errors: { { Issue } }?,
}
```

- `path`: Array of path segments from the root to the failing value (`{}` at the root; string property keys for objects and 1-based numeric indices for arrays, nested to arbitrary depth).
- `code`: Zod-style machine-readable issue code. `rime.fromJsonSchema` reuses existing codes wherever semantics align and adds `not_unique` (`uniqueItems`), `invalid_contains` (`contains`), and `invalid_not` (`not`).
- `keyword`: The JSON Schema keyword that failed (for example `"type"`, `"minLength"`, `"maxLength"`, `"pattern"`, `"minimum"`, `"maximum"`, `"exclusiveMinimum"`, `"exclusiveMaximum"`, `"multipleOf"`, `"const"`, `"enum"`, `"not"`, `"required"`, `"additionalProperties"`, `"propertyNames"`, `"minProperties"`, `"maxProperties"`, `"prefixItems"`, `"items"`, `"minItems"`, `"maxItems"`, `"uniqueItems"`, `"contains"`, `"anyOf"`, `"oneOf"`).
- `schemaPath`: RFC 6901 JSON Pointer fragment anchored at `#` pointing to the failing keyword in `schema.definition` (or prefixed with the resource base URI for non-root embedded or external schemas loaded via `rime.fromJsonSchema`). Every `~` in a pointer token (including object property names) is escaped as `~0`, and every `/` is escaped as `~1`. Unlike `path` (which uses 1-based array indices), `schemaPath` and JSON Pointer references use zero-based array indices (for example `#/allOf/0/pattern`, `#/properties/a~1b/type`, or `#/anyOf/0/type`).
- `message`: Plain English sentence naming the target and violated rule (for example `"Value must be at least 3 characters."`). When `oneOf` matches more than one subschema, `message` includes every matching branch location.
- `errors`: Optional list of per-branch `Issue` arrays (`{ { Issue } }?`). `nil` on normal issues; populated on `invalid_union` issues (`rime.union`, `anyOf`, and zero-match `oneOf`) with one issue list per branch in declaration order, recursively rebased when nested.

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
	read success: true,
	read data: T,
}

export type SafeParseFailure = {
	read success: false,
	read issues: { Issue },
}

export type SafeParseResult<T> = SafeParseSuccess<T> | SafeParseFailure
```

All fields on `SafeParseSuccess<T>` and `SafeParseFailure` are declared read-only. Under strict Luau v2 type checking, callers cannot assign to `success`, `data`, or `issues`, and typed safe-parse outcomes are covariant in their payload type when passed where broader result types are expected.

## Exported Luau Types

The `rime` module exports twenty-two types directly:

- `AnySchema`: Read-only schema contract with `definition`, `parse`, `safeParse`, and `check` returning `any`.
- `ArraySchema<T>`: Generic schema type for contiguous arrays with `:min`, `:max`, `:length`, `:nonempty`, and wrapper methods.
- `FromJsonSchemaOptions`: Options table accepted by `rime.fromJsonSchema` (`{ read documents: ({ JsonSchema } | { [string]: JsonSchemaDocument })? }`).
- `Infer<SchemaType>`: Compile-time generic type alias that extracts the parsed Luau value type from a Rime schema type under Luau's v2 type solver.
- `Issue`: Validation failure record (`path`, `code`, `keyword`, `schemaPath`, `message`, and optional `errors`).
- `IssueCode`: Union of machine-readable issue codes.
- `JsonSchema`: JSON Schema 2020-12 definition table type.
- `JsonSchemaDocument`: Document input accepted by `rime.fromJsonSchema` (`JsonSchema | boolean`).
- `LiteralValue`: Allowed primitive literal types (`string | number | boolean | nil`).
- `LooseObjectSchema<T = any>`: Generic schema type for loose-mode object schemas (with `T` defaulting to `any`), preserving known field types alongside a string-indexed map for extra entries and exposing `:strict`, `:loose`, and wrapper methods.
- `NumberSchema`: Numeric schema type with range, integer, divisibility, and wrapper methods.
- `ObjectSchema<T = any>`: Generic schema type for string-keyed object tables (with `T` defaulting to `any`) exposing `:strict`, `:loose`, and wrapper methods.
- `ObjectShape`: Dictionary mapping string field names to `AnySchema`.
- `ParseError`: Structured error table raised by `Schema:parse`.
- `PathSegment`: Path segment type (`string | number`).
- `SafeParseFailure`: Failed result branch of `SafeParseResult<T>` with read-only `success` and `issues` fields.
- `SafeParseResult<T>`: Tagged union returned by `Schema:safeParse`.
- `SafeParseSuccess<T>`: Successful result branch of `SafeParseResult<T>` with read-only `success` and `data` fields.
- `Schema<T>`: Core typed schema contract with `definition`, `parse`, `safeParse`, `check`, and wrapper methods.
- `SchemaLike<T>`: Generic read-only schema contract with `definition`, `parse`, `safeParse`, and `check` returning `T`.
- `StringSchema`: String schema type with length, regex, and wrapper methods.
- `WrappedSchema<T>`: Wrapped schema contract with `definition`, `parse`, `safeParse`, `check`, `:optional`, `:nullable`, and `:default`.

## Companion Package: `rime/rime_fs`

`rime/rime_fs` (`0.1.0`) is a standalone companion Luau package under the `rime` pesde scope for loading, canonically encoding, writing, and verifying JSON Schema 2020-12 files on Lune and Lute. Shipping these operations in a companion package keeps core `rime/rime` completely free of runtime calls so Roblox consumers never pull in incompatible filesystem modules.

### Runtime Support, Resolution, and Immutability

- **Supported runtimes:** Supports only Lune and Lute. Runtime detection and all host filesystem and JSON bindings are isolated behind an internal adapter using protected dynamic loading. Running filesystem or JSON decoding operations on another runtime raises an error.
- **Core Rime resolution:** The companion package declares a standard pesde dependency on core Rime (`^0.1.0`). At runtime, it tries the package-local installed dependency first before falling back to the repository core library, allowing use both when installed through pesde and directly inside a freshly cloned monorepo checkout prior to publishing. For static type exports, the `rime_fs` type module resolves core Rime's type definitions through a repository-relative reference, which assumes a monorepo directory layout until standalone package resolution is finalized.
- **Immutability:** The exported `rime_fs` package table is frozen (`table.freeze`) and cannot be modified at runtime.
- **Cross-runtime JSON `null` normalization:** Decoded JSON `null` values normalize to Luau `nil` across both runtimes, removing Lute `null` sentinels and non-primitive marker keys so decoded structures match Lune plain tables identically.

### Usage Example

```luau
--!strict

local rime = require("@pkg/rime")
local rimeFs = require("@pkg/rime_fs")

-- Load a primary schema file with no auxiliary documents
local userFromDisk = rimeFs.load("schemas/user.json")

-- Load with an ordered list of $id-bearing auxiliary schema files
local orderFromDisk = rimeFs.load("schemas/order.json", {
	documents = { "schemas/item.json" },
})

-- Load with a retrieval-URI-to-path map (loaded in sorted URI key order)
local mappedFromDisk = rimeFs.load("schemas/order.json", {
	documents = {
		["https://example.com/schemas/item.json"] = "schemas/item.json",
	},
})

-- Encode, emit, and verify a Rime schema definition on disk
local userSchema = rime.object({
	username = rime.string():min(3):max(20),
	age = rime.integer():min(0):optional(),
})

local jsonText = rimeFs.encode(userSchema)
rimeFs.emit(userSchema, "schemas/user.json")
local matchesDisk = rimeFs.matches(userSchema, "schemas/user.json") -- true
```

### API Reference

| Function | Signature | Default | Description |
| --- | --- | --- | --- |
| `rimeFs.load` | `(path: string, options?: LoadOptions) -> Schema<any>` | `options` omitted (primary file only) | Reads, decodes, normalizes, and compiles a JSON Schema 2020-12 file (and optional auxiliary files) into a frozen Rime validator. |
| `rimeFs.encode` | `(schema: AnySchema) -> string` | None | Encodes `schema.definition` into deterministic, canonical JSON text. |
| `rimeFs.emit` | `(schema: AnySchema, path: string) -> ()` | None | Writes the exact canonical JSON bytes from `encode(schema)` directly to `path`. |
| `rimeFs.matches` | `(schema: AnySchema, path: string) -> boolean` | None | Checks byte-for-byte whether the file on disk at `path` matches `encode(schema)`. |

#### `rimeFs.load(path: string, options: LoadOptions?) -> Schema<any>`

Reads a JSON Schema 2020-12 file from disk, decodes its JSON content, and compiles it into a frozen `Schema<any>` validator exposing `definition`, `parse`, `safeParse`, `check`, `optional`, `nullable`, and `default`.

- **Default:** When `options` is omitted (`nil`), loads only the primary schema file at `path` with no auxiliary documents.
- **Path validation:** Requires `path` to be a non-empty string.
- **Options validation:** When provided, `options` must be a plain string-keyed table allowing only the optional read-only `documents` key (`read documents: ({ string } | { [string]: string })?`, omitted by default). Read-only covariance lets callers pass either a path array or a string-keyed URI map directly under Luau's v2 type solver while preventing mutation of `documents` under strict type checking.
- **Auxiliary documents (`options.documents`):** Accepts either:
  - a dense 1-based array of non-empty file path strings (for self-identifying auxiliary schemas carrying an internal `$id`), loaded in list order; or
  - a string-keyed lookup table mapping retrieval URIs to non-empty file path strings (for auxiliary schemas identified by retrieval URI), with lookup keys sorted before loading so file reading and error reporting stay deterministic.
- **Null normalization:** Decoded JSON `null` values normalize to Luau `nil` on both Lune and Lute, stripping Lute `null` sentinels and non-primitive marker keys so decoded structures match Lune plain tables.
- **Error diagnostics:** Missing or unreadable files, invalid JSON syntax, and schema compilation failures throw errors that include the failing file path (including auxiliary document paths) and preserve underlying diagnostic details.

#### `rimeFs.encode(schema: AnySchema) -> string`

Serializes `schema.definition` to deterministic, canonical JSON text using a dedicated canonical encoder rather than delegating to Lune or Lute built-in JSON encoders.

- **Default:** None; `schema` is required.
- **Input validation:** Requires a valid `AnySchema` table exposing a `definition` table alongside `parse`, `safeParse`, and `check` functions. Refuses non-schema values, cyclic tables, non-JSON types (`function`, `thread`, `userdata`), invalid table key types, mixed tables, sparse arrays, and non-finite numbers (`NaN`, `+inf`, `-inf`).
- **Determinism:** Produces byte-for-byte identical output across repeated invocations and across both Lune and Lute.

#### `rimeFs.emit(schema: AnySchema, path: string) -> ()`

Encodes `schema` via the canonical JSON encoder and writes those exact bytes directly to `path`.

- **Default:** None; both `schema` and `path` are required.
- **Path and directory behavior:** Requires a non-empty `path` string. Writes directly without creating missing parent directories; write failures (including missing parent directories) raise an error that includes `path` and preserves underlying diagnostic details.

#### `rimeFs.matches(schema: AnySchema, path: string) -> boolean`

Compares the raw bytes on disk at `path` directly against `rimeFs.encode(schema)` to detect both semantic drift and formatting discrepancies.

- **Default:** None; both `schema` and `path` are required.
- **Path validation:** Requires a non-empty `path` string.
- **Comparison behavior:** Returns `true` only when `path` is an existing file whose raw bytes match `rimeFs.encode(schema)` identically. Returns `false` if `path` is missing, is not a file, or differs by any byte (including CRLF line endings, a missing trailing LF, whitespace differences, or object key order).
- **Read errors:** Throws an error naming `path` (and preserving underlying diagnostic details) if reading an existing file fails.

### Canonical JSON Format

`rimeFs.encode` and `rimeFs.emit` follow a fixed canonical JSON format so committed schema artifacts and drift checks are identical across repeated runs and both runtimes:

- **Object key order:** Object keys are sorted in ascending ASCII byte order at every nesting depth.
- **Indentation and separators:** Non-empty objects and arrays span multiple lines, indented with one tab (`\t`) per depth level, with one space after colons (`: `) and sibling items separated by a comma followed by LF (`,\n`).
- **Line endings:** Uses LF (`\n`) line endings exclusively (never CRLF) and always ends with exactly one trailing LF.
- **Empty tables:** Empty tables are written inline as `{}`. Because empty Luau tables carry no distinction between empty objects and empty arrays, any empty table inside a schema definition serializes as `{}`.
- **Integers and `-0`:** Finite whole numbers with magnitude up to `2^53` (`9007199254740992`) serialize without decimal points or exponents, and negative zero (`-0`) normalizes to `0`.
- **Floating-point numbers:** Non-integer finite numbers and finite numbers with magnitude above `2^53` serialize using the shortest of 15, 16, or 17 significant digits that round-trips identically to the IEEE 754 double value, stripping leading zeros from exponents. `NaN` and infinities are refused.
- **Strings:** Quotation marks (`\"`), backslashes (`\\`), backspace (`\b`), form feed (`\f`), newline (`\n`), carriage return (`\r`), and tab (`\t`) use short escapes; all other ASCII control bytes (`0` through `31`) use lowercase four-digit hex Unicode escapes (`\u00xx`); higher UTF-8 bytes are kept unescaped.

### Interfaces and Types

`rime/rime_fs` exports `LoadOptions` directly and re-exports twelve shared validation and JSON Schema types as direct aliases of core `rime/rime` definitions, guaranteeing type identity across both packages:

- `LoadOptions`: Options record (`{ read documents: ({ string } | { [string]: string })? }`) with an optional read-only `documents` field (omitted by default) holding either an ordered path list (`{ string }`) or a map from retrieval URIs to file paths (`{ [string]: string }`).
- `AnySchema`: Direct alias of core `rime/rime`'s untyped schema interface with read-only `definition`, `parse`, `safeParse`, and `check` members.
- `FromJsonSchemaOptions`: Direct alias of core `rime/rime`'s `FromJsonSchemaOptions` record (`{ read documents: ({ JsonSchema } | { [string]: JsonSchemaDocument })? }`).
- `Issue`: Direct alias of core `rime/rime`'s validation issue record (`path`, `code`, `keyword`, `schemaPath`, `message`, and optional `errors`).
- `IssueCode`: Direct alias of core `rime/rime`'s validation issue code union.
- `JsonSchema`: Direct alias of core `rime/rime`'s JSON Schema object table type.
- `JsonSchemaDocument`: Direct alias of core `rime/rime`'s `JsonSchema | boolean` union.
- `PathSegment`: Direct alias of core `rime/rime`'s `string | number` union.
- `SafeParseFailure`: Direct alias of core `rime/rime`'s failed parse outcome (`{ read success: false, read issues: { Issue } }`).
- `SafeParseResult<T>`: Direct alias of core `rime/rime`'s `SafeParseSuccess<T> | SafeParseFailure` union.
- `SafeParseSuccess<T>`: Direct alias of core `rime/rime`'s successful parse outcome (`{ read success: true, read data: T }`).
- `Schema<T>`: Direct alias of core `rime/rime`'s generic schema interface with read-only `definition`, `parse`, `safeParse`, `check`, `optional`, `nullable`, and `default` members.
- `WrappedSchema<T>`: Direct alias of core `rime/rime`'s generic wrapped schema interface with read-only `definition`, `parse`, `safeParse`, `check`, `optional`, `nullable`, and `default` members.

### Error Reporting

All errors caused by missing or unreadable files, write failures, invalid JSON syntax, or schema compilation failures include the failing file path (including auxiliary document paths passed via `options.documents`) and preserve the underlying diagnostic details.

## Companion Package: `rime/rime_types`

`rime/rime_types` (`0.1.0`) is a standalone pure Luau companion package under the `rime` pesde scope that generates a deterministic `--!strict` Luau type module and a structured widening report from an already-decoded JSON Schema Draft 2020-12 table or boolean. It has no runtime dependencies and no dependency on core `rime/rime`, runs on Roblox, Lune, and Lute, and performs all work in memory without disk I/O or a command-line interface.

The exported `rime_types` module table is frozen (`table.freeze`) and exposes only the `generate` function alongside its exported Luau types.

### Usage Example

```luau
--!strict

local rimeTypes = require("@pkg/rime_types")

local result = rimeTypes.generate({
	["$defs"] = {
		status = { enum = { "pending", "paid", "cancelled" } },
	},
	type = "object",
	properties = {
		id = { type = "integer" },
		status = { ["$ref"] = "#/$defs/status" },
		notes = { type = { "string", "null" } },
		items = {
			type = "array",
			items = { type = "string" },
		},
	},
	required = { "id", "status", "items" },
}, {
	name = "Order",
})

print(result.source)
for _, entry in ipairs(result.widened) do
	print(entry.path, entry.keyword)
end
```

### API Reference

#### `rimeTypes.generate(document: JsonSchemaDocument, options: GenerateOptions) -> GenerateResult`

Lowers a decoded JSON Schema Draft 2020-12 document into deterministic `--!strict` Luau type source code and a sorted list of static widenings.

- **Defaults:** None. Both `document` and `options.name` are required.
- **Input validation:** Throws on invalid inputs:
  - `document` must be a boolean or a plain string-keyed table.
  - `options` must be a plain table containing only `name` (extra option keys are rejected).
  - `name` must be a valid non-keyword, non-builtin Luau type identifier.
- **Return value:** Returns a `GenerateResult` table containing `source` (the generated Luau module text) and `widened` (an array of `WidenedEntry` records, empty when nothing is widened).

### Type Lowering Rules

#### Boolean Schemas and Primitives

- **Boolean schemas:** `true` lowers to `unknown`; `false` lowers to `never`.
- **Single types:** `"string"` lowers to `string`, `"boolean"` lowers to `boolean`, `"number"` and `"integer"` both collapse to `number` (Luau has no separate integer type), and `"null"` lowers to `nil` (matching how Luau JSON decoders represent `null` at runtime).
- **Type arrays:** A `type` array lowers to a Luau union of its member types (for example, `{ "string", "null" }` lowers to `string | nil`).

#### `const` and `enum`

- **Singletons and numeric widening:** String and boolean entries in `const` or `enum` lower to Luau singleton literal types (such as `"admin"` or `true`). Numeric entries widen to `number`, because Luau has no numeric singleton types.
- **Sibling `type` filtering:** When a schema declares `const` or `enum` alongside `type`, the entries are filtered against the declared type instead of intersecting literals with the primitive type. Contradictory combinations where no entry matches the declared type yield `never`.
- **Plain-table `null` limitation:** Because Luau tables cannot retain `nil` values under a key or inside contiguous arrays, decoded schemas carrying `null` in `const` or `enum` cannot preserve that `null` entry through plain Luau table input.

#### Objects

- **Property ordering and key quoting:** Properties are emitted in sorted order. Keys that are Luau reserved keywords or invalid identifiers are bracket-quoted (`["..."]`), while valid identifiers and contextual keywords such as `type` and `read` stay unquoted.
- **Optionality and `nil`:** Non-required properties are marked optional with `?`, except when the property type already includes `nil` or `unknown` (omitting redundant nullable optional syntax). Optional properties whose schema lowers to `never` (such as a `false` schema) are emitted as `nil` rather than invalid optional `never` syntax. Because JSON `null` maps to Luau `nil`, an omitted optional property is statically indistinguishable from an explicitly `null` value on the same property.
- **Required keys absent from `properties`:** Keys listed in `required` that do not appear in `properties` are still emitted on the table type. Their type is `never` when `additionalProperties` is `false`, otherwise the active indexer type if present, otherwise `unknown`.
- **Closed vs. open object indexers:**
  - Object tables stay closed when `properties` or `required` are declared without `additionalProperties`.
  - Bare objects (`{ type = "object" }`) and objects with `additionalProperties = true` emit a `[string]: unknown` indexer.
  - `additionalProperties = false` emits an empty table `{}` when no properties are declared, or keeps the table closed alongside declared properties.
  - A schema-valued `additionalProperties` emits `[string]: <type>`.
  - Objects declaring `patternProperties`, `dependentSchemas`, or `if` force an open string indexer so valid extra properties still type-check.

#### Arrays

- **Homogeneous array lowering:** `items` and `prefixItems` lower to homogeneous Luau arrays (`{ T }`).
- **Tuple collapse:** Because Luau has no positional tuple table type, `prefixItems` collapses positional elements into a homogeneous array of the union of element types, incorporating `items` unless `items` is `false`. An empty `prefixItems` paired with `items = false` lowers to `{ never }`.

#### Combinators and Sibling Keywords

- **Unions (`anyOf`, `oneOf`):** Both `anyOf` and `oneOf` map to Luau unions (`|`). Because Luau has no exclusive-union operator, `oneOf` collapses into an ordinary union without exclusivity.
- **Intersections (`allOf` and `$ref` siblings):** `allOf` branches and sibling keywords alongside `$ref` combine via intersections (`&`), with identity simplification and precedence parentheses where needed.

### References, Definitions, and Recursion

- **Transitively referenced `$defs`:** Only transitively referenced local `$defs` entries are emitted as named exported aliases, sorted alphabetically before the root type alias. Unreferenced `$defs` entries are omitted from both the generated module and the widening report.
- **Name sanitization:** Referenced `$defs` keys are sanitized in alphabetical order into unique valid Luau type names. Invalid characters become underscores (`_`), empty or digit-leading names receive a leading underscore, Luau keywords or builtin type names receive a trailing underscore, and collisions append `_2` upward.
- **Root and local pointers:** Root self-references (`"#"`) reuse the root alias directly. Other valid local JSON Pointer references outside `$defs` are inlined at the usage site rather than emitted as named aliases.
- **Recursion and cycle breaking:** Guarded recursive references through tables or arrays produce valid recursive Luau type aliases, supporting both self and mutual recursion. Direct unguarded type alias cycles (which Luau's type checker rejects) are broken to `unknown` without adding an entry to `widened`.

### Widening Report and Silent Validation Facets

- **Recorded widenings (`widened`):** Constructs that Luau cannot express statically widen to `unknown` and are recorded in `result.widened`, sorted by escaped JSON Pointer `path` then `keyword`:
  - `not`
  - `if` (with `then` and `else`)
  - `dependentSchemas`
  - `patternProperties`
  - `$ref` targets that are non-local, plain-name anchors (`$anchor`), missing, invalid, non-string, or self-cyclic inline references
- **Silent runtime facets:** Validation keywords that constrain runtime values without changing static shape are omitted silently with no entries in `widened`. This includes `minLength`, `maxLength`, `pattern`, `minimum`, `maximum`, `exclusiveMinimum`, `exclusiveMaximum`, `multipleOf`, `minItems`, `uniqueItems`, `minProperties`, `maxProperties`, and `default`.

### Generated Module Format

`rimeTypes.generate` applies a fixed, deterministic formatting policy so generated modules are consistent across runs without a separate formatting step:

- **Module structure:** Starts with `--!strict`, exports sorted aliases for transitively referenced local `$defs` entries followed by the root type alias (`export type <name> = ...`), and ends with `return nil`.
- **Indentation and line endings:** Uses tab indentation (`\t`), LF (`\n`) line endings without carriage returns, and a single trailing newline.
- **Ordering and wrapping:** Object properties and exported definitions are sorted deterministically, and long unions or intersections wrap at 100 columns.
- **String literal quoting:** Chooses single quotes for string literals that contain double quotes without single quotes, and double quotes otherwise, matching standard Luau formatting rules.

### Exported Luau Types

`rime/rime_types` exports five Luau types:

- `JsonSchema`: Plain JSON Schema object table type (`{ [string]: any }`).
- `JsonSchemaDocument`: Document input accepted by `generate` (`JsonSchema | boolean`).
- `GenerateOptions`: Options table accepted by `generate` (`{ read name: string }`); `name` is required and extra option keys are rejected.
- `WidenedEntry`: Single widening record (`{ read path: string, read keyword: string }`).
- `GenerateResult`: Return type of `generate` (`{ read source: string, read widened: { WidenedEntry } }`); `widened` is empty when nothing is widened.

## Conformance

Rime is verified against the non-optional Draft 2020-12 cases of the official JSON Schema Test Suite (2,201 evaluated tests), producing identical counts on both Lune and Lute:

| Outcome | Count | Notes |
| --- | --- | --- |
| Passed | 818 | Validation result matches the suite expectation |
| Refused by keyword name | 1,357 | Load-time error naming one of the 14 unsupported Draft 2020-12 keywords |
| Excluded | 26 | Deliberate Luau representation or regex-subset design limits |
| Failed | 0 | Zero unexpected failures on both Lune and Lute |
| **Total** | **2,201** | Non-optional Draft 2020-12 test cases |

- **Scope:** Optional test suite cases and `format` assertion behavior are outside the scope of these conformance counts.
- **Runtime normalization:** The test runtime adapter decodes JSON `null` to Luau `nil` and strips Lute userdata object markers so Lune and Lute deliver identical plain Luau tables matching Rime's `null` representation.
- **Stale-exclusion guard:** The conformance runner fails if any entry in its exclusion table stops matching an active test case.

### Refused Keywords (1,357 Tests Across 14 Keywords)

The 1,357 refused tests are rejected eagerly at load time by naming one of the 14 unsupported Draft 2020-12 keywords:

- `$anchor` (including plain-name fragments in `$ref`)
- `$dynamicAnchor`
- `$dynamicRef`
- `$vocabulary` (including `$schema` targeting a registered metaschema declaring `$vocabulary`)
- `contentEncoding`
- `contentMediaType`
- `contentSchema`
- `dependentRequired`
- `dependentSchemas`
- `format`
- `maxContains`
- `minContains`
- `unevaluatedItems`
- `unevaluatedProperties`

### Excluded Tests (26 Tests)

Every excluded test is tracked explicitly for one of three deliberate design limits:

#### JSON `null` Decodes to Luau `nil`, Which Tables Cannot Store (10 Tests)

- `allOf.json` — `allOf with base schema` — `valid`
- `const.json` — `const with null` — `not null is invalid`
- `contains.json` — `contains with null instance elements` — `allows null items`
- `enum.json` — `heterogeneous enum-with-null validation` — `null is valid`
- `items.json` — `items and subitems` — `valid items`
- `items.json` — `items and subitems` — `fewer items is valid`
- `patternProperties.json` — `regexes are not anchored by default and are case sensitive` — `recognized members are accounted for`
- `uniqueItems.json` — `uniqueItems validation` — `non-unique heterogeneous types are invalid`
- `uniqueItems.json` — `uniqueItems with prefixItems and items=false` — `extra items are invalid even if unique`
- `uniqueItems.json` — `uniqueItems=false with prefixItems and items=false` — `extra items are invalid even if unique`

#### Empty JSON Objects `{}` and Empty Arrays `[]` Share Luau `{}` (7 Tests)

- `contains.json` — `contains keyword validation` — `not array is valid`
- `contains.json` — `contains keyword with boolean schema false` — `non-arrays are valid - object`
- `minProperties.json` — `minProperties validation` — `ignores arrays`
- `required.json` — `required validation` — `ignores arrays`
- `required.json` — `required properties whose names are Javascript object property names` — `ignores arrays`
- `type.json` — `object type matches objects` — `an array is not an object`
- `type.json` — `array type matches arrays` — `an object is not an array`

#### Regex Subset Refuses Unicode Property Escapes (`\p{...}`) by Design (9 Tests)

- `pattern.json` — `pattern with Unicode property escape requires unicode mode` — `ASCII letters match`
- `pattern.json` — `pattern with Unicode property escape requires unicode mode` — `Non-ASCII letters match`
- `pattern.json` — `pattern with Unicode property escape requires unicode mode` — `Digits do not match`
- `pattern.json` — `pattern with Unicode property escape` — `a valid case with a Unicode letter`
- `pattern.json` — `pattern with Unicode property escape` — `another valid case with multiple Unicode letters`
- `pattern.json` — `pattern with Unicode property escape` — `an invalid case where the string contains digits`
- `patternProperties.json` — `patternProperties with Unicode property escape` — `Unicode letter property name matches`
- `patternProperties.json` — `patternProperties with Unicode property escape` — `Unicode letter property name matches but value type is incorrect`
- `patternProperties.json` — `patternProperties with Unicode property escape` — `Non-letter property name does not match pattern`

## Known Limitations

- **Nullable-only object fields stay required:** Because Luau tables cannot distinguish a key assigned `nil` from a missing key, an object field marked solely `:nullable()` rejects `nil` or absent values as required unless also wrapped with `:optional()` or `:default(...)`.
- **Default values are not validated:** Values supplied to `:default(...)` are not validated against the inner schema at construction or parse time.
- **`:default(...)` before `:optional()` metadata mismatch:** Chaining `:default(...)` before `:optional()` causes `nil` to parse as `nil` (because the outer `:optional()` short-circuits first) while keeping `default` in the emitted JSON Schema definition.
- **Contradictory array bounds are accepted:** Contradictory array bounds (such as `:min(5):max(2)` or conflicting `:length(...)` calls) are accepted at construction and produce an unsatisfiable schema rather than raising an error.
- **Dynamic schemas loaded via `rime.fromJsonSchema`:** `rime.fromJsonSchema` returns `Schema<any>` because JSON Schema documents are loaded dynamically at runtime and cannot be inferred statically with `rime.Infer`. Use `rime/rime_types` to generate static Luau types from decoded JSON Schema documents.
- **Static inference caveats for `rime.Infer`:** Unannotated string or boolean arguments passed to `rime.literal` or `rime.enum` widen to `string` or `boolean` unless explicitly asserted with singleton types, and numeric literals always resolve to `number` because Luau lacks numeric singleton types. Chaining `:default(...)` after `:optional()` or `:nullable()` keeps the inferred type optional (`T?`) rather than narrowing away `nil`, and calling `:strict()` on a `LooseObjectSchema<T>` preserves `LooseObjectSchema<T>` statically instead of dropping the extra-key indexer. While top-level `rime.Infer` supports intersection schema types, object property shapes and union option lists expect table, union, `any`, or `never` schema types.
- **Strip and loose modes share JSON Schema output:** Both default strip mode and `:loose()` mode omit `additionalProperties` from `definition`, leaving the two behaviors indistinguishable in exported schema metadata.
- **Deferred builder and validation features:** Builder-side tagged unions, intersections, key-value records, fixed tuples, recursive builder definitions, and object shape helpers (picking, omitting, extending), along with static inference for those builders, as well as custom refinements (`refine`), output transformations (`transform`), built-in string formats, and custom error messages, remain deferred to future releases.
- **Deferred Draft 2020-12 keywords in `rime.fromJsonSchema`:** Fourteen Draft 2020-12 keywords (`$anchor`, `$dynamicAnchor`, `$dynamicRef`, `$vocabulary`, `contentEncoding`, `contentMediaType`, `contentSchema`, `dependentRequired`, `dependentSchemas`, `format`, `maxContains`, `minContains`, `unevaluatedItems`, and `unevaluatedProperties`) are not implemented and are refused by name at load time. Format assertion semantics and optional conformance suite cases also remain deferred.
- **No JSON text parsing, serialization, or file I/O in core `rime/rime`:** `rime.fromJsonSchema` accepts only already-decoded Luau tables or booleans so core Rime stays runtime-free for Roblox consumers. File loading, canonical JSON serialization, writing, and drift checking on Lune and Lute are provided by the separate `rime/rime_fs` companion package.
- **Lune and Lute only for `rime/rime_fs`:** Filesystem and JSON decoding operations in `rime/rime_fs` support only Lune and Lute and raise an error on other runtimes (including Roblox).
- **Empty tables serialize as `{}` in `rime/rime_fs`:** Because empty Luau tables carry no array marker, any empty array inside a schema definition serializes as an empty JSON object (`{}`) in `rimeFs.encode` and `rimeFs.emit`; distinguishing empty arrays from empty objects would require an explicit convention.
- **No automatic parent-directory creation in `rimeFs.emit`:** Calling `rimeFs.emit` on a path whose parent directories do not exist fails rather than creating intermediate directories automatically.
- **Luau v2 type solver required for static analysis and `rime.Infer`:** `rime/rime`, `rime/rime_fs`, and `rime/rime_types` declare read-only table properties on schema interfaces, `FromJsonSchemaOptions`, `LoadOptions`, `SafeParseSuccess`, `SafeParseFailure`, `GenerateOptions`, `WidenedEntry`, and `GenerateResult`, and `rime.Infer` depends on Luau's v2 type computations. Static type checking and compile-time inference require Luau's v2 type solver, because earlier solver implementations report false-positive diagnostics on read-only properties and cannot evaluate `rime.Infer`. Under strict v2 type checking, callers cannot assign to or mutate those read-only fields.
- **Deferred registry publishing and monorepo type resolution:** Publishing `rime/rime`, `rime/rime_fs`, and `rime/rime_types` to a pesde registry is deferred, so consumer installation from a registry has not yet been verified end-to-end. `rime/rime_types` is self-contained with no dependency on core `rime/rime`. Although `rime_fs` declares a `^0.1.0` registry dependency and checks its package-local dependency folder before falling back to the repository core library at runtime, its type module resolves core Rime's type definitions via a repository-relative reference that assumes a monorepo directory layout. Aligning cross-package require conventions and type resolution with standalone package installation remains deferred.
- **`null`-to-`nil` static ambiguity in `rime/rime_types`:** Mapping JSON `null` to Luau `nil` makes an omitted optional property statically indistinguishable from an explicitly `null` value (for example, in partial patch payloads where omitting a field preserves existing state while `null` clears it). Separating those states statically would require a custom sentinel convention.
- **Lossy static approximations in `rime/rime_types`:** `integer` and `number` both collapse to `number`, numeric `const` and `enum` literals widen to `number`, `prefixItems` collapses tuples into homogeneous union arrays, `oneOf` collapses into an ordinary union without exclusivity, and direct unguarded alias cycles break to `unknown` without adding an entry to `widened`.
- **Local-only references in `rime/rime_types`:** External schema URIs, relative document references, `$id` base resolution, and plain `$anchor` references widen to `unknown` (recorded in `widened`) rather than resolving across documents or anchors.
- **Deferred ecosystem tooling:** Writing generated Luau type modules to files, file watching, glob matching, and a command-line interface remain deferred to callers or future packages.
- **IEEE 754 double-precision numeric limits:** Numeric validation remains bounded by Luau's IEEE 754 double-precision number type, including exactness of integers exceeding 53-bit precision.
- **No regex flags:** Patterns always match case-sensitively with single-line `^`/`$` semantics.
- **No JSON `null` sentinel in Luau tables:** Because Luau tables omit `nil` entries and array iteration stops at `nil` holes, no sentinel representation has been decided for JSON `null` inside table fields. As a result, `rime.enum` only accepts strings, finite numbers, and booleans; `rime.literal(nil).definition` emits `{ type = "null" }` instead of `{ const = nil }`; in `rime.fromJsonSchema`, JSON `null` cannot be stored as a table-valued `const` or inside an `enum` list, nor can object fields set to `nil` be distinguished from absent keys; and in `rime/rime_types`, decoded schemas carrying `null` in `const` or `enum` cannot preserve that `null` entry through plain Luau table input.
