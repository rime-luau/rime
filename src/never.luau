--!strict

local clone = require("./clone")
local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type WrappedSchema<T> = types.WrappedSchema<T>

local function validateNever(_value: unknown): { Issue }
	return {
		issue.makeIssue(
			{},
			"invalid_type",
			"not",
			issue.makeSchemaPath({ "not" }),
			"is not allowed by never schema"
		),
	}
end

local function createNever(): Schema<never>
	local frozenDefinition = clone.freezeDeep({ ["not"] = {} }) :: JsonSchema

	local schema: Schema<never> = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: Schema<never>, value: unknown): never
			error(issue.makeParseError(validateNever(value)), 2)
		end,
		safeParse = function(_self: Schema<never>, value: unknown): SafeParseResult<never>
			return {
				success = false,
				issues = validateNever(value),
			}
		end,
		check = function(_self: Schema<never>, value: unknown): { Issue }
			return validateNever(value)
		end,
		optional = function(self: Schema<never>): WrappedSchema<never?>
			return schemaBase.optional(self :: any) :: WrappedSchema<never?>
		end,
		nullable = function(self: Schema<never>): WrappedSchema<never?>
			return schemaBase.nullable(self :: any) :: WrappedSchema<never?>
		end,
		default = function(self: Schema<never>, defaultValue: never): Schema<never>
			return schemaBase.default(self :: any, defaultValue :: any) :: Schema<never>
		end,
		annotate = function(self: Schema<never>, key: string, value: unknown): Schema<never>
			return schemaBase.annotate(self :: any, key, value) :: Schema<never>
		end,
	})

	return schema
end

return createNever
