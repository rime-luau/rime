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

local username = rime.string():min(3):max(20):regex("^[a-z0-9_]+$")

-- Parse returns the validated value or raises a RimeError table
local name = username:parse("ada_lovelace") -- "ada_lovelace"

-- Safe parse returns a tagged result instead of throwing
local result = username:safeParse("A!")
if result.success then
	print(result.data)
else
	for _, issue in ipairs(result.issues) do
		print(issue.code, issue.schemaPath, issue.message)
	end
end

-- Check returns the list of issues directly (empty table when valid)
local issues = username:check("ada_lovelace") -- {}

-- Every schema exposes a frozen JSON Schema 2020-12 definition
print(username.definition.type) -- "string"
print(username.definition.minLength) -- 3
print(username.definition.maxLength) -- 20
print(username.definition.pattern) -- "^[a-z0-9_]+$"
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

## Core Guarantees

- **Immutable by construction:** The root `rime` module, every schema object, and every `schema.definition` table are deeply frozen. Chaining a check always returns a new frozen schema and never mutates the original.
- **Caller inputs stay untouched:** When `parse` or `safeParse` succeeds on a table value (for example with `rime.any()` or `rime.unknown()`), the table is deep-cloned while preserving cyclic references.
- **All constraint failures reported together:** A base type mismatch stops immediately with one `invalid_type` issue. Once the base type matches, every attached constraint runs and all failures are returned together.
- **Structured errors:** `parse` raises a `RimeError` table with `name`, `issues`, `message`, and a `__tostring` metamethod, so callers catching errors via `pcall` can inspect individual issues while logs still render a readable sentence.
- **Portable regular expressions:** `StringSchema:regex` uses a built-in ECMA-262 subset matcher with visited-state memoization to prevent catastrophic backtracking, and rejects unsupported regex syntax at build time with named errors.

## Documentation

See the [API Reference](docs/reference.md) for complete documentation of:

- Every primitive builder, chained check, and JSON Schema 2020-12 output
- Numeric precision rules (including decimal `multipleOf` evaluation) and UTF-8 string length counting
- The supported and refused ECMA-262 regular expression subset
- Issue records, issue codes, RFC 6901 JSON Pointer `schemaPath` rules, and `RimeError`
- All exported Luau types

## Current Scope (0.1.0)

Rime 0.1.0 focuses on primitive schemas, string and numeric refinements, portable regex matching, and eager JSON Schema 2020-12 definitions. The following are not yet included:

- Composite schemas (arrays, objects, unions, optional/nullable wrappers, defaults); root validation therefore always reports an empty `path` (`{}`).
- Custom validation hooks (`refine`), output transformations (`transform`), built-in string formats, and custom error messages.
- External JSON Schema import/export and JSON Schema Test Suite conformance tooling.
- Regular expression flags (such as case-insensitive or multiline mode); patterns match case-sensitively with single-line anchor semantics.
- Including `nil` inside `rime.enum(...)` (Luau array iteration stops at `nil` holes).
