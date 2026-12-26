--!strict

local infer = require("./infer")

export type Infer<S> = infer.Infer<S>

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

export type ParseError = {
	name: string,
	issues: { Issue },
	message: string,
}

export type SafeParseSuccess<T> = {
	read success: true,
	read data: T,
}

export type SafeParseFailure = {
	read success: false,
	read issues: { Issue },
}

export type SafeParseResult<T> = SafeParseSuccess<T> | SafeParseFailure

export type JsonSchema = { [string]: any }

export type JsonSchemaDocument = JsonSchema | boolean

export type FromJsonSchemaOptions = {
	read documents: ({ JsonSchema } | { [string]: JsonSchemaDocument })?,
}

export type LiteralValue = string | number | boolean | nil

export type AnySchema = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> any,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<any>,
	read check: (self: any, value: unknown) -> { Issue },
}

export type SchemaLike<T> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> T,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<T>,
	read check: (self: any, value: unknown) -> { Issue },
}

export type WrappedSchema<T> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> T,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<T>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<T>,
	read nullable: (self: any) -> WrappedSchema<T>,
	read default: (self: any, value: T) -> WrappedSchema<T>,
	read annotate: (self: any, key: string, value: unknown) -> WrappedSchema<T>,
}

export type Schema<T> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> T,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<T>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<T?>,
	read nullable: (self: any) -> WrappedSchema<T?>,
	read default: (self: any, value: T) -> Schema<T>,
	read annotate: (self: any, key: string, value: unknown) -> Schema<T>,
}

export type StringSchema = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> string,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<string>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<string?>,
	read nullable: (self: any) -> WrappedSchema<string?>,
	read default: (self: any, value: string) -> Schema<string>,
	read annotate: (self: any, key: string, value: unknown) -> Schema<string>,
	read min: (self: any, length: number) -> StringSchema,
	read max: (self: any, length: number) -> StringSchema,
	read length: (self: any, exact: number) -> StringSchema,
	read regex: (self: any, pattern: string) -> StringSchema,
}

export type NumberSchema = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> number,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<number>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<number?>,
	read nullable: (self: any) -> WrappedSchema<number?>,
	read default: (self: any, value: number) -> Schema<number>,
	read annotate: (self: any, key: string, value: unknown) -> Schema<number>,
	read min: (self: any, minimum: number) -> NumberSchema,
	read max: (self: any, maximum: number) -> NumberSchema,
	read gt: (self: any, exclusiveMinimum: number) -> NumberSchema,
	read lt: (self: any, exclusiveMaximum: number) -> NumberSchema,
	read int: (self: any) -> NumberSchema,
	read multipleOf: (self: any, step: number) -> NumberSchema,
}

export type ObjectShape = { [string]: AnySchema }

export type LooseObjectSchema<T = any> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> T,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<T>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<T?>,
	read nullable: (self: any) -> WrappedSchema<T?>,
	read default: (self: any, value: T) -> Schema<T>,
	read annotate: (self: any, key: string, value: unknown) -> Schema<T>,
	read strict: (self: any) -> LooseObjectSchema<T>,
	read loose: (self: any) -> LooseObjectSchema<T>,
}

export type ObjectSchema<T = any> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> T,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<T>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<T?>,
	read nullable: (self: any) -> WrappedSchema<T?>,
	read default: (self: any, value: T) -> Schema<T>,
	read annotate: (self: any, key: string, value: unknown) -> Schema<T>,
	read strict: (self: any) -> ObjectSchema<T>,
	read loose: (self: any) -> LooseObjectSchema<infer.LooseObject<T>>,
}

export type ArraySchema<T> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> { T },
	read safeParse: (self: any, value: unknown) -> SafeParseResult<{ T }>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<{ T }?>,
	read nullable: (self: any) -> WrappedSchema<{ T }?>,
	read default: (self: any, value: { T }) -> Schema<{ T }>,
	read annotate: (self: any, key: string, value: unknown) -> Schema<{ T }>,
	read min: (self: any, count: number) -> ArraySchema<T>,
	read max: (self: any, count: number) -> ArraySchema<T>,
	read length: (self: any, exact: number) -> ArraySchema<T>,
	read nonempty: (self: any) -> ArraySchema<T>,
}

return {}
