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

export type Issue = {
	path: { PathSegment },
	code: IssueCode,
	keyword: string,
	schemaPath: string,
	message: string,
}

export type ParseError = {
	name: string,
	issues: { Issue },
	message: string,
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

export type LiteralValue = string | number | boolean | nil

export type Schema<T> = {
	read definition: JsonSchema,
	read parse: (self: Schema<T>, value: unknown) -> T,
	read safeParse: (self: Schema<T>, value: unknown) -> SafeParseResult<T>,
	read check: (self: Schema<T>, value: unknown) -> { Issue },
}

export type StringSchema = {
	read definition: JsonSchema,
	read parse: (self: StringSchema, value: unknown) -> string,
	read safeParse: (self: StringSchema, value: unknown) -> SafeParseResult<string>,
	read check: (self: StringSchema, value: unknown) -> { Issue },
	read min: (self: StringSchema, length: number) -> StringSchema,
	read max: (self: StringSchema, length: number) -> StringSchema,
	read length: (self: StringSchema, exact: number) -> StringSchema,
	read regex: (self: StringSchema, pattern: string) -> StringSchema,
}

export type NumberSchema = {
	read definition: JsonSchema,
	read parse: (self: NumberSchema, value: unknown) -> number,
	read safeParse: (self: NumberSchema, value: unknown) -> SafeParseResult<number>,
	read check: (self: NumberSchema, value: unknown) -> { Issue },
	read min: (self: NumberSchema, minimum: number) -> NumberSchema,
	read max: (self: NumberSchema, maximum: number) -> NumberSchema,
	read gt: (self: NumberSchema, exclusiveMinimum: number) -> NumberSchema,
	read lt: (self: NumberSchema, exclusiveMaximum: number) -> NumberSchema,
	read int: (self: NumberSchema) -> NumberSchema,
	read multipleOf: (self: NumberSchema, step: number) -> NumberSchema,
}

return {}
