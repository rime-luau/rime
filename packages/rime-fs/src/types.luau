--!strict

local core = require("../../../src/types")

export type PathSegment = core.PathSegment
export type IssueCode = core.IssueCode
export type Issue = core.Issue
export type SafeParseSuccess<T> = core.SafeParseSuccess<T>
export type SafeParseFailure = core.SafeParseFailure
export type SafeParseResult<T> = core.SafeParseResult<T>
export type JsonSchema = core.JsonSchema
export type JsonSchemaDocument = core.JsonSchemaDocument
export type FromJsonSchemaOptions = core.FromJsonSchemaOptions
export type AnySchema = core.AnySchema
export type WrappedSchema<T> = core.WrappedSchema<T>
export type Schema<T> = core.Schema<T>

export type LoadOptions = {
	read documents: ({ string } | { [string]: string })?,
}

return {}
