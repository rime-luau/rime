# Rime

Zero-dependency Luau schema validation modeled on Zod, with a frozen JSON Schema 2020-12 definition table on every schema.

Rime 0.1.0 is pure Luau with no host-specific imports or Roblox globals. It runs identically on Roblox, Lune, and Lute, and passes strict Luau type checking under the new type solver.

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

## Core Guarantees

- **Immutable by construction:** The root `rime` module, every schema object, and every `schema.definition` table are deeply frozen. Chaining a check, object mode, or wrapper always returns a new frozen schema and never mutates the original.
- **Caller inputs stay untouched:** Parsing always produces fresh tables without mutating caller inputs (including object outputs, deep-cloned unknown keys in `:loose()` mode, array outputs, and fresh deep clones for `:default(...)` on every `nil` parse). `check` validates and reports issues only, without mutating inputs or inserting defaults.
- **All constraint failures reported together:** A base type mismatch stops immediately with one `invalid_type` issue. Once the base type matches, every attached constraint runs and all failures are returned together with full nested `path` and RFC 6901 `schemaPath` pointers. Failed unions emit a single `invalid_union` issue carrying per-branch issue arrays in `errors`.
- **Structured errors:** `parse` raises a `RimeError` table with `name`, `issues`, `message`, and a `__tostring` metamethod, so callers catching errors via `pcall` can inspect individual issues while logs still render a readable sentence.
- **Portable regular expressions:** `StringSchema:regex` uses a built-in ECMA-262 subset matcher with visited-state memoization to prevent catastrophic backtracking, and rejects unsupported regex syntax at build time with named errors.

## Documentation

See the [API Reference](docs/reference.md) for complete documentation of:

- Every primitive builder, structural builder (`object`, `array`, `union`), universal wrapper (`optional`, `nullable`, `default`), chained check, and JSON Schema 2020-12 output
- Luau table classification rules, unknown-key modes, wrapper chaining semantics, numeric precision rules (including decimal `multipleOf` evaluation), and UTF-8 string length counting
- The supported and refused ECMA-262 regular expression subset
- Issue records (including nested `path` and union `errors`), issue codes, RFC 6901 JSON Pointer `schemaPath` rules, and `RimeError`
- All exported Luau types and known limitations

## Current Scope

Rime supports primitive schemas, string and numeric refinements, portable regex matching, structural schemas (`object`, `array`, `union`), universal wrappers (`optional`, `nullable`, `default`), and eager JSON Schema 2020-12 definitions. The following are not yet included:

- Additional structural features: tagged unions, intersections, key-value records, fixed tuples, recursive definitions, and object shape helpers (picking, omitting, extending).
- Custom validation hooks (`refine`), output transformations (`transform`), built-in string formats, and custom error messages.
- External JSON Schema import/export and JSON Schema Test Suite conformance tooling.
- Regular expression flags (such as case-insensitive or multiline mode); patterns match case-sensitively with single-line anchor semantics.
- Including `nil` inside `rime.enum(...)` (Luau array iteration stops at `nil` holes).
