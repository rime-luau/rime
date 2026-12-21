# Rime

Zero-dependency Luau schema validation modeled on Zod, with a frozen JSON Schema 2020-12 definition table on every schema and `rime.fromJsonSchema` to compile decoded JSON Schema 2020-12 documents into frozen validators.

Rime 0.1.0 is pure Luau with no host-specific imports or Roblox globals. It runs identically on Roblox, Lune, and Lute. Both core `rime/rime` and the companion package `rime/rime_fs` (`0.1.0`) pass strict Luau type checking under Luau's v2 type solver (which is required for static analysis because option, schema, and parse result types declare read-only properties). For Lune and Lute projects that load, serialize, write, or verify JSON Schema 2020-12 files on disk, `rime/rime_fs` provides filesystem and canonical JSON utilities while keeping core `rime/rime` completely runtime-free.

## Installation

Install `rime/rime` with [pesde](https://pesde.dev):

```sh
pesde add rime/rime
```

- **Package:** `rime/rime`
- **Version:** `0.1.0`
- **Target:** Pure Luau (`luau`)
- **Dependencies:** None
- **License:** MIT

For JSON Schema file loading, canonical JSON encoding, file emission, and drift checking on Lune and Lute, add the companion package `rime/rime_fs`:

```sh
pesde add rime/rime_fs
```

- **Package:** `rime/rime_fs`
- **Version:** `0.1.0`
- **Runtimes:** Lune and Lute only
- **Dependencies:** `rime/rime` (`^0.1.0`)

> Note: Publishing both `rime/rime` and `rime/rime_fs` to a pesde registry is deferred. In a monorepo checkout, `rime_fs` checks its package-local installed dependency first and falls back to the repository core library at runtime, and its re-exported core type definitions resolve through a repository-relative reference.

## Quick Start

```luau
--!strict

local rime = require("@pkg/rime")

local userSchema = rime.object({
	username = rime.string():min(3):max(20):regex("^[a-z0-9_]+$"),
	tags = rime.array(rime.string()):nonempty():default({ "member" }),
	bio = rime.string():optional(),
})

-- Parse returns a fresh validated table (stripping unknown keys and applying defaults)
-- or raises a RimeError table
local user = userSchema:parse({ username = "ada_lovelace", extra = true })
-- { username = "ada_lovelace", tags = { "member" } }

-- Safe parse returns a tagged result instead of throwing
local result = userSchema:safeParse({ username = "A!" })
if result.success then
	print(result.data)
else
	for _, issue in ipairs(result.issues) do
		print(issue.code, issue.schemaPath, issue.message)
	end
end

-- Check returns the list of issues directly without mutating inputs or inserting defaults
local issues = userSchema:check({ username = "ada_lovelace" }) -- {}

-- Every schema exposes a frozen JSON Schema 2020-12 definition
print(userSchema.definition.type) -- "object"
print(userSchema.definition.required[1]) -- "username"
```

## Primitives and Checks

| Builder | Validates | Chained Checks |
| --- | --- | --- |
| `rime.string()` | Strings | `:min(n)`, `:max(n)`, `:length(n)`, `:regex(pattern)` |
| `rime.number()` | Finite numbers (`NaN`, `inf`, `-inf` rejected) | `:min(n)`, `:max(n)`, `:gt(n)`, `:lt(n)`, `:int()`, `:multipleOf(n)` |
| `rime.integer()` | Finite whole numbers (including `1.0`) | `:min(n)`, `:max(n)`, `:gt(n)`, `:lt(n)`, `:int()`, `:multipleOf(n)` |
| `rime.boolean()` | Booleans (`true` or `false`) | -- |
| `rime.literal(expected)` | Exact string, finite number, boolean, or `nil` | -- |
| `rime.enum(allowed)` | One of a non-empty list of strings, finite numbers, or booleans | -- |
| `rime.null()` | Luau `nil` | -- |
| `rime.any()` | Any value (typed `any`) | -- |
| `rime.unknown()` | Any value (typed `unknown`) | -- |
| `rime.never()` | Rejects every value (typed `never`) | -- |

## Structural Schemas and Wrappers

| Builder / Method | Validates / Behavior | Chained Modifiers |
| --- | --- | --- |
| `rime.object(shape)` | String-keyed tables (empty tables `{}` accepted); strips unknown keys by default | `:strict()`, `:loose()` |
| `rime.array(item)` | Contiguous 1-based arrays without gaps (empty tables `{}` accepted) | `:min(n)`, `:max(n)`, `:length(n)`, `:nonempty()` |
| `rime.union(options)` | Matches the first passing branch in a non-empty contiguous list of schemas | -- |
| `schema:optional()` | Accepts `nil` and excludes the field from an enclosing object's `required` list | `:optional()`, `:nullable()`, `:default(v)` |
| `schema:nullable()` | Accepts `nil` via an `anyOf` null branch (stays required on objects unless also optional or defaulted) | `:optional()`, `:nullable()`, `:default(v)` |
| `schema:default(value)` | Returns a fresh deep clone of `value` on `nil`, excludes the field from `required`, and sets `definition.default` | `:optional()`, `:nullable()`, `:default(v)` |

Every primitive, structural, and wrapped schema supports `:optional()`, `:nullable()`, and `:default(value)`.

## Loading JSON Schema 2020-12

Use `rime.fromJsonSchema(document, options?)` to compile an already-decoded JSON Schema Draft 2020-12 table or boolean (`true` / `false`) into a frozen `Schema<any>`:

```luau
--!strict

local rime = require("@pkg/rime")

local orderSchema = rime.fromJsonSchema({
	["$id"] = "https://example.com/schemas/order.json",
	type = "object",
	properties = {
		id = { type = "integer", minimum = 1 },
		items = {
			type = "array",
			minItems = 1,
			uniqueItems = true,
			items = { ["$ref"] = "item.json" },
		},
	},
	required = { "id", "items" },
	additionalProperties = false,
}, {
	documents = {
		{
			["$id"] = "https://example.com/schemas/item.json",
			type = "object",
			properties = {
				sku = { type = "string", pattern = "^[A-Z0-9-]+$" },
				qty = { type = "integer", minimum = 1 },
			},
			required = { "sku", "qty" },
		},
	},
})

local result = orderSchema:safeParse({
	id = 42,
	items = { { sku = "BOOK-1", qty = 2 } },
})
```

- **Draft 2020-12 coverage:** Supports boolean schemas, single and multi-type checks, structural `const` and `enum` equality, UTF-8 string lengths and patterns, finite numeric ranges and decimal `multipleOf`, object properties, `patternProperties`, `additionalProperties`, `propertyNames`, property counts, tuple `prefixItems`, `items`, array bounds, `uniqueItems`, `contains`, combinators (`allOf`, `anyOf`, `oneOf`, `not`), conditionals (`if` / `then` / `else`), local/embedded/cross-document `$ref` with sibling keywords, external `options.documents` as either a `$id`-bearing schema list or a retrieval-URI map of schema objects or booleans, recursive definitions, and passive shape-checked annotations.
- **Strict load-time checks:** Enforces a fixed Draft 2020-12 keyword allowlist, compiles regexes and resolves references eagerly, and throws at load time citing the offending JSON Pointer (naming `$anchor` on plain-name `$ref` fragments and `$vocabulary` when `$schema` targets a registered metaschema declaring `$vocabulary`).
- **Draft 2020-12 conformance:** Verified against all 2,201 non-optional Draft 2020-12 cases of the official JSON Schema Test Suite (818 passed, 1,357 refused by keyword name across 14 unsupported keywords, 26 excluded for deliberate Luau/regex design limits, and 0 failed), with identical counts on Lune and Lute.
- **Round-trip fidelity:** Every Rime builder schema's `.definition` round-trips through `rime.fromJsonSchema` with matching acceptance behavior.

## Filesystem and Canonical JSON (`rime/rime_fs`)

The standalone `rime/rime_fs` companion package (`0.1.0`) handles reading, compiling, canonically encoding, writing, and verifying JSON Schema 2020-12 files on Lune and Lute, keeping core `rime/rime` completely free of host runtime calls for Roblox consumers.

```luau
--!strict

local rime = require("@pkg/rime")
local rimeFs = require("@pkg/rime_fs")

-- Load a JSON Schema 2020-12 file with auxiliary $id-bearing schema files
local orderSchema = rimeFs.load("schemas/order.json", {
	documents = { "schemas/item.json" },
})

-- Or map retrieval URIs to file paths for schemas without an internal $id
local mappedOrderSchema = rimeFs.load("schemas/order.json", {
	documents = {
		["https://example.com/schemas/item.json"] = "schemas/item.json",
	},
})

-- Encode a schema definition to canonical JSON, write it, or check for drift
local userSchema = rime.object({
	username = rime.string():min(3):max(20),
})

local canonicalJson = rimeFs.encode(userSchema)
rimeFs.emit(userSchema, "schemas/user.json")
local inSync = rimeFs.matches(userSchema, "schemas/user.json") -- true
```

| Function | Signature | Behavior |
| --- | --- | --- |
| `rimeFs.load` | `(path: string, options?: LoadOptions) -> Schema<any>` | Reads and decodes a JSON Schema file (plus optional auxiliary files in `options.documents`) and compiles a frozen Rime validator. |
| `rimeFs.encode` | `(schema: AnySchema) -> string` | Serializes `schema.definition` into canonical, deterministic JSON text. |
| `rimeFs.emit` | `(schema: AnySchema, path: string) -> ()` | Writes the exact canonical JSON bytes from `encode` to `path` without creating missing parent directories. |
| `rimeFs.matches` | `(schema: AnySchema, path: string) -> boolean` | Compares raw bytes on disk against `encode(schema)`, returning `false` if missing, non-file, or differing by any byte. |

- **Lune and Lute only:** Supports only Lune and Lute (normalizing decoded JSON `null` to Luau `nil` across both runtimes); invoking filesystem or JSON decoding operations on another runtime raises an error. The exported `rime_fs` module table is frozen.
- **Deterministic canonical JSON:** Uses a dedicated canonical encoder rather than runtime built-ins so output is byte-identical across repeated runs and both runtimes: object keys are sorted in ascending ASCII byte order at every level, indented with tabs, LF-delimited with one trailing LF, whole numbers up to `2^53` omit decimals, floats preserve exact round-trip precision, and empty tables serialize inline as `{}`.
- **Path-aware errors:** Missing or unreadable files, write failures, invalid JSON, and schema compilation errors always include the failing file path (including auxiliary document paths) and preserve underlying diagnostic details.
- **Shared Luau types:** Re-exports twelve validation and JSON Schema types directly from core `rime/rime` alongside `LoadOptions`, guaranteeing type identity across both packages under Luau's v2 type solver.

## Core Guarantees

- **Immutable by construction:** The root `rime` module, every schema object (including schemas loaded via `rime.fromJsonSchema`), and every `schema.definition` table are deeply frozen. Chaining a check, object mode, or wrapper always returns a new frozen schema and never mutates the original, and mutating caller schema tables after loading never affects validation.
- **Caller inputs stay untouched:** Parsing always produces fresh tables without mutating caller inputs (including object outputs, deep-cloned unknown keys in `:loose()` mode, array outputs, deep-cloned tables returned from `rime.fromJsonSchema` validators, and fresh deep clones for `:default(...)` on every `nil` parse). `check` validates and reports issues only, without mutating inputs or inserting defaults.
- **All constraint failures reported together:** A base type mismatch stops immediately with one `invalid_type` issue. Once the base type matches, every attached constraint runs and all failures are returned together with full nested `path` and RFC 6901 `schemaPath` pointers. Failed unions (`rime.union`, `anyOf`, and zero-match `oneOf`) emit a single `invalid_union` issue carrying per-branch issue arrays in `errors`, while multi-match `oneOf` failures list every matching branch location in the issue message.
- **Structured errors:** `parse` raises a `RimeError` table with `name`, `issues`, `message`, and a `__tostring` metamethod, so callers catching errors via `pcall` can inspect individual issues while logs still render a readable sentence.
- **Portable regular expressions:** `StringSchema:regex`, `pattern`, and `patternProperties` use a built-in ECMA-262 subset matcher with visited-state memoization to prevent catastrophic backtracking, and reject unsupported regex syntax at build or load time with named errors.

## Documentation

See the [API Reference](docs/reference.md) for complete documentation of:

- Every primitive builder, structural builder (`object`, `array`, `union`), universal wrapper (`optional`, `nullable`, `default`), chained check, and JSON Schema 2020-12 output
- `rime.fromJsonSchema`, supported and refused Draft 2020-12 keywords, `$ref` and `options.documents` resolution, recursion handling, and passive annotations
- Luau table classification rules, unknown-key modes, wrapper chaining semantics, numeric precision rules (including decimal `multipleOf` evaluation), and UTF-8 string length counting
- The supported and refused ECMA-262 regular expression subset
- Issue records (including nested `path` and union `errors`), issue codes (`not_unique`, `invalid_contains`, `invalid_not`, and core codes), RFC 6901 JSON Pointer `schemaPath` rules, and `RimeError`
- The `rime/rime_fs` companion package (`load`, `encode`, `emit`, `matches`, `LoadOptions`), canonical JSON serialization rules, runtime normalization, and path-aware error reporting
- All exported Luau types, Draft 2020-12 conformance results (totals, refused keywords, and excluded tests with reasons), and known limitations

## Current Scope

Core Rime (`rime/rime`) supports primitive schemas, string and numeric refinements, portable regex matching, structural schemas (`object`, `array`, `union`), universal wrappers (`optional`, `nullable`, `default`), eager JSON Schema 2020-12 definitions, and compiling decoded JSON Schema Draft 2020-12 tables or booleans via `rime.fromJsonSchema` (verified against the official Draft 2020-12 non-optional test suite). The standalone `rime/rime_fs` companion package adds JSON Schema file loading, canonical JSON encoding, file writing, and byte-level drift checking on Lune and Lute. The following are not yet included:

- Additional builder-side structural features: tagged unions, intersections, key-value records, fixed tuples, recursive builder definitions, and object shape helpers (picking, omitting, extending).
- Custom validation hooks (`refine`), output transformations (`transform`), built-in string formats, and custom error messages.
- Fourteen deferred Draft 2020-12 keywords in `rime.fromJsonSchema` (refused by name at load time): `$anchor`, `$dynamicAnchor`, `$dynamicRef`, `$vocabulary`, `contentEncoding`, `contentMediaType`, `contentSchema`, `dependentRequired`, `dependentSchemas`, `format`, `maxContains`, `minContains`, `unevaluatedItems`, and `unevaluatedProperties`, as well as format assertion semantics and optional test suite cases.
- Raw JSON text parsing, schema serialization, and file I/O inside core `rime/rime` itself (provided separately for Lune and Lute by `rime/rime_fs`).
- Luau type generation from schemas, file watching, glob matching, CLI tooling, automatic parent-directory creation in `rimeFs.emit`, and publishing `rime/rime` and `rime/rime_fs` to a pesde registry.
- Regular expression flags (such as case-insensitive or multiline mode); patterns match case-sensitively with single-line anchor semantics.
- A sentinel representation for JSON `null` inside Luau table fields (such as a `null` `const`, `nil` entries inside `rime.enum(...)` or `enum` arrays, or distinguishing explicit `null` object properties from omitted required keys).
