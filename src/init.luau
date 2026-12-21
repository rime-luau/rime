--!strict

local createAny = require("@self/any")
local createArray = require("@self/array")
local createBoolean = require("@self/boolean")
local createEnum = require("@self/enum")
local loadFromJsonSchema = require("@self/from_json_schema")
local infer = require("@self/infer")
local createLiteral = require("@self/literal")
local createNever = require("@self/never")
local createNull = require("@self/null")
local numberSchemas = require("@self/number")
local createObject = require("@self/object")
local createString = require("@self/string")
local types = require("@self/types")
local createUnion = require("@self/union")
local createUnknown = require("@self/unknown")

export type Infer<S> = infer.Infer<S>
export type PathSegment = types.PathSegment
export type IssueCode = types.IssueCode
export type Issue = types.Issue
export type ParseError = types.ParseError
export type SafeParseSuccess<T> = types.SafeParseSuccess<T>
export type SafeParseFailure = types.SafeParseFailure
export type SafeParseResult<T> = types.SafeParseResult<T>
export type JsonSchema = types.JsonSchema
export type JsonSchemaDocument = types.JsonSchemaDocument
export type FromJsonSchemaOptions = types.FromJsonSchemaOptions
export type LiteralValue = types.LiteralValue
export type AnySchema = types.AnySchema
export type SchemaLike<T> = types.SchemaLike<T>
export type WrappedSchema<T> = types.WrappedSchema<T>
export type Schema<T> = types.Schema<T>
export type StringSchema = types.StringSchema
export type NumberSchema = types.NumberSchema
export type ObjectShape = types.ObjectShape
export type LooseObjectSchema<T = any> = types.LooseObjectSchema<T>
export type ObjectSchema<T = any> = types.ObjectSchema<T>
export type ArraySchema<T> = types.ArraySchema<T>

--[=[
	Creates a string schema with JSON Schema `{ type = "string" }`.
	Takes no arguments.
	Returns a StringSchema supporting `:min(n)`, `:max(n)`, `:length(n)`, and `:regex(pattern)`.
	Refuses non-string values; check builders refuse negative/non-integer lengths and unsupported regex constructs.
]=]
local function stringSchema(): StringSchema
	return createString()
end

--[=[
	Creates a finite number schema with JSON Schema `{ type = "number" }`.
	Takes no arguments.
	Returns a NumberSchema supporting `:min(n)`, `:max(n)`, `:gt(n)`, `:lt(n)`, `:int()`, and `:multipleOf(n)`.
	Refuses non-numbers, NaN, and infinities; check builders refuse non-finite bounds and `multipleOf <= 0`.
]=]
local function numberSchema(): NumberSchema
	return numberSchemas.number()
end

--[=[
	Creates an integer schema with JSON Schema `{ type = "integer" }`.
	Takes no arguments.
	Returns a NumberSchema that accepts finite numbers with no fractional part (such as `1.0`).
	Refuses non-numbers, NaN, infinities, and numbers with fractional parts.
]=]
local function integerSchema(): NumberSchema
	return numberSchemas.integer()
end

--[=[
	Creates a boolean schema with JSON Schema `{ type = "boolean" }`.
	Takes no arguments.
	Returns a Schema<boolean>.
	Refuses any value whose Luau type is not `"boolean"`.
]=]
local function booleanSchema(): Schema<boolean>
	return createBoolean()
end

--[=[
	Creates a literal schema matching a single exact value (`{ const = value }`).
	Takes a string, finite number, boolean, or nil.
	Returns a Schema<T> matching only values equal to `value`.
	Refuses tables, functions, NaN, and infinities when built, and refuses any non-matching value when parsed.
]=]
local function literalSchema<T>(value: T): Schema<T>
	return createLiteral(value)
end

--[=[
	Creates an enum schema matching one of a fixed list of values (`{ enum = { ... } }`).
	Takes a non-empty array of strings, finite numbers, or booleans.
	Returns a Schema<T> matching any entry in `values`.
	Refuses empty lists or unsupported entries when built, and refuses values not in the list when parsed.
]=]
local function enumSchema<T>(values: { T }): Schema<T>
	return createEnum(values)
end

--[=[
	Creates a null schema with JSON Schema `{ type = "null" }`.
	Takes no arguments; uses Luau `nil` because JSON's null has no distinct Luau value.
	Returns a Schema<nil>.
	Refuses any non-nil value.
]=]
local function nullSchema(): Schema<nil>
	return createNull()
end

--[=[
	Creates a schema that accepts every value with JSON Schema `{}` and type `any`.
	Takes no arguments.
	Returns a Schema<any> that clones table inputs on parse so the input is never mutated.
	Refuses nothing.
]=]
local function anySchema(): Schema<any>
	return createAny()
end

--[=[
	Creates a schema that accepts every value with JSON Schema `{}` and type `unknown`.
	Takes no arguments.
	Returns a Schema<unknown> that clones table inputs on parse so the input is never mutated.
	Refuses nothing.
]=]
local function unknownSchema(): Schema<unknown>
	return createUnknown()
end

--[=[
	Creates a schema that rejects every value with JSON Schema `{ not = {} }`.
	Takes no arguments.
	Returns a Schema<never>.
	Refuses every input value.
]=]
local function neverSchema(): Schema<never>
	return createNever()
end

--[=[
	Creates an object schema with JSON Schema `{ type = "object", properties = ..., required = ... }`.
	Takes a table mapping string property names to schemas.
	Returns an ObjectSchema supporting `:strict()` and `:loose()`; by default unknown keys are stripped on parse.
	Refuses non-table shapes, non-string shape keys, or non-schema entries at build time, and refuses non-object tables, missing required keys, failing properties, or (when strict) unknown keys when parsed.
]=]
local function objectSchema<Shape>(shape: Shape): ObjectSchema<infer.InferObject<Shape>>
	return createObject(shape)
end

--[=[
	Creates an array schema with JSON Schema `{ type = "array", items = ... }`.
	Takes an item schema.
	Returns an ArraySchema<T> supporting `:min(n)`, `:max(n)`, `:length(n)`, and `:nonempty()`.
	Refuses non-schema items and negative/non-integer bounds at build time, and refuses non-tables, tables with non-index keys, arrays with nil holes, out-of-range lengths, and failing items when parsed.
]=]
local function arraySchema<Item>(item: Item): ArraySchema<infer.Infer<Item>>
	return createArray(item)
end

--[=[
	Creates a union schema with JSON Schema `{ anyOf = { ... } }`.
	Takes a non-empty contiguous list of schemas.
	Returns a Schema<T> whose first matching option wins and produces the parsed value.
	Refuses empty lists, sparse lists, or non-schema entries at build time, and reports one `invalid_union` issue carrying each option's issues when no option matches.
]=]
local function unionSchema<Options>(options: Options): Schema<infer.InferUnion<Options>>
	return createUnion(options)
end

--[=[
	Loads a decoded JSON Schema 2020-12 document (table or boolean) into a rime Schema<any>.
	Takes `document` and optional `options` (`{ documents = ... }` as an array of external schemas with `$id` or a map from retrieval URI to schema for cross-document `$ref` resolution).
	Returns a frozen Schema<any> that checks values according to the document's JSON Schema 2020-12 rules and clones table values on parse.
	Refuses unknown keywords, malformed keyword values, unsupported regex constructs, and unresolved references at load time with errors naming the JSON Pointer of the problem.
]=]
local function fromJsonSchema(
	document: JsonSchemaDocument,
	options: FromJsonSchemaOptions?
): Schema<any>
	return loadFromJsonSchema(document, options)
end

local rime = {
	string = stringSchema,
	number = numberSchema,
	integer = integerSchema,
	boolean = booleanSchema,
	literal = literalSchema,
	enum = enumSchema,
	null = nullSchema,
	any = anySchema,
	unknown = unknownSchema,
	never = neverSchema,
	object = objectSchema,
	array = arraySchema,
	union = unionSchema,
	fromJsonSchema = fromJsonSchema,
}

table.freeze(rime)

return rime
