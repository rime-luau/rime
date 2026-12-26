# Rime

Rime is schema validation for Luau, modeled on [Zod](https://zod.dev). You describe the shape of your data once, and Rime checks values against it, gives you the static Luau type for free, and speaks JSON Schema in both directions.

It is pure Luau with no dependencies, and it runs the same on Roblox, Lune and Lute.

## Installing

Rime is installed with [pesde](https://pesde.dev) from this repository. Add it to your `pesde.toml`:

```toml
[dependencies]
rime = { repo = "rime-luau/rime", rev = "v0.1.0" }
```

Then run `pesde install`.

## A first schema

```luau
--!strict
local rime = require("@pkg/rime")

local User = rime.object({
	name = rime.string():min(3):max(20),
	tags = rime.array(rime.string()):default({ "member" }),
	bio = rime.string():optional(),
})

type User = rime.Infer<typeof(User)>

local user: User = User:parse({ name = "ada", extra = true })
-- { name = "ada", tags = { "member" } }: unknown keys are stripped, defaults filled in
```

`parse` returns a new value and raises an error if the input does not match. `safeParse` returns the result instead of raising, so you can read every problem at once:

```luau
local result = User:safeParse({ name = "a" })
if not result.success then
	for _, issue in result.issues do
		print(issue.code, issue.message)
	end
end
```

Neither one ever changes the value you pass in.

## What you can describe

Strings, numbers and integers with their usual checks (lengths, ranges, patterns, multiples); booleans, literals and enums; objects, arrays, tuples and records; unions, including discriminated unions that pick their option by a field; and any of these made optional, nullable, or given a default. Objects drop unknown keys by default, and `:strict()` or `:loose()` changes that.

## JSON Schema

Every Rime schema carries its JSON Schema 2020-12 form in `schema.definition`, so you can publish it for editors and other tools. In the other direction, `rime.fromJsonSchema` turns a JSON Schema document into a Rime validator, following `$ref` across files you provide:

```luau
local Order = rime.fromJsonSchema(decodedOrderSchema, {
	documents = { decodedItemSchema },
})
```

A keyword Rime does not support is an error naming where it appears, never silently ignored.

## Companion packages

Two optional packages live in this repository under `packages/`:

- **`rime_fs`** reads and writes JSON Schema files on Lune and Lute, and can check that a file on disk still matches the schema in your code.
- **`rime_types`** generates a Luau type module from a JSON Schema document, for schemas you load at runtime and so cannot infer.

## Learn more

The [reference](docs/reference.md) covers every builder and method, the exact rules for issues and errors, the JSON Schema keywords and regular expression syntax Rime supports, and both companion packages.

Rime is young: the API follows Zod's and may change between minor versions until 1.0.

## License

MIT
