--!strict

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

export type SafeParseSuccess<T> = {
	success: true,
	data: T,
}

export type SafeParseFailure = {
	success: false,
	issues: { Issue },
}

export type SafeParseResult<T> = SafeParseSuccess<T> | SafeParseFailure

export type JsonSchema = { [string]: any }

export type JsonSchemaDocument = JsonSchema | boolean

export type FromJsonSchemaOptions = {
	documents: ({ JsonSchema } | { [string]: JsonSchemaDocument })?,
}

export type AnySchema = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> any,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<any>,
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
}

export type Schema<T> = {
	read definition: JsonSchema,
	read parse: (self: any, value: unknown) -> T,
	read safeParse: (self: any, value: unknown) -> SafeParseResult<T>,
	read check: (self: any, value: unknown) -> { Issue },
	read optional: (self: any) -> WrappedSchema<T?>,
	read nullable: (self: any) -> WrappedSchema<T?>,
	read default: (self: any, value: T) -> Schema<T>,
}

export type LoadOptions = {
	documents: ({ string } | { [string]: string })?,
}

return {}
