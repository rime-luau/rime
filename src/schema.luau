--!strict

local clone = require("./clone")
local createAnnotate = require("./annotate")
local createDefault = require("./default")
local issue = require("./issue")
local createNullable = require("./nullable")
local createOptional = require("./optional")
local types = require("./types")

type AnySchema = types.AnySchema
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type SchemaHooks = createOptional.SchemaHooks
type SchemaLike<T> = types.SchemaLike<T>
type WrappedSchema<T> = types.WrappedSchema<T>

export type Validator = (value: unknown) -> { Issue }

local missingAllowed: { [AnySchema]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function markAllowsMissing(schema: AnySchema): ()
	missingAllowed[schema] = true
end

local function allowsMissing(schema: AnySchema): boolean
	return missingAllowed[schema] == true
end

local function isSchema(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	local tbl = value :: { [any]: any }
	return type(tbl.definition) == "table"
		and type(tbl.parse) == "function"
		and type(tbl.safeParse) == "function"
		and type(tbl.check) == "function"
end

local function runParse<T>(validator: Validator, value: unknown, convert: (unknown) -> T): T
	local issues = validator(value)
	if #issues > 0 then
		error(issue.makeParseError(issues), 2)
	end
	return convert(clone.cloneValue(value))
end

local function runSafeParse<T>(
	validator: Validator,
	value: unknown,
	convert: (unknown) -> T
): SafeParseResult<T>
	local issues = validator(value)
	if #issues > 0 then
		return {
			success = false,
			issues = issues,
		}
	end
	return {
		success = true,
		data = convert(clone.cloneValue(value)),
	}
end

local function parseFromSafe<T>(safeParseFn: (value: unknown) -> SafeParseResult<T>, value: unknown): T
	local res = safeParseFn(value)
	if not res.success then
		error(issue.makeParseError(res.issues), 2)
	end
	return res.data
end

local makeFromSafeParse: <T>(
	definition: JsonSchema,
	checkFn: (value: unknown) -> { Issue },
	safeParseFn: (value: unknown) -> SafeParseResult<T>
) -> Schema<T>

local hooks: SchemaHooks

local function optional<T>(inner: SchemaLike<T>): WrappedSchema<T?>
	return createOptional(inner, hooks)
end

local function nullable<T>(inner: SchemaLike<T>): WrappedSchema<T?>
	return createNullable(inner, hooks)
end

local function withDefault<T>(inner: SchemaLike<T>, defaultValue: T): Schema<T>
	return createDefault(inner, defaultValue, hooks)
end

local function annotate<T>(inner: SchemaLike<T>, key: string, value: unknown): Schema<T>
	return createAnnotate(inner, key, value, hooks)
end

makeFromSafeParse = function<T>(
	definition: JsonSchema,
	checkFn: (value: unknown) -> { Issue },
	safeParseFn: (value: unknown) -> SafeParseResult<T>
): Schema<T>
	local frozenDefinition = clone.freezeDeep(clone.cloneValue(definition) :: JsonSchema)

	local schema: Schema<T> = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: any, value: unknown): T
			return parseFromSafe(safeParseFn, value)
		end,
		safeParse = function(_self: any, value: unknown): SafeParseResult<T>
			return safeParseFn(value)
		end,
		check = function(_self: any, value: unknown): { Issue }
			return checkFn(value)
		end,
		optional = function(self: Schema<T>): WrappedSchema<T?>
			return optional(self)
		end,
		nullable = function(self: Schema<T>): WrappedSchema<T?>
			return nullable(self)
		end,
		default = function(self: Schema<T>, defaultValue: T): Schema<T>
			return withDefault(self, defaultValue)
		end,
		annotate = function(self: Schema<T>, key: string, value: unknown): Schema<T>
			return annotate(self, key, value)
		end,
	})

	return schema
end

hooks = {
	makeFromSafeParse = makeFromSafeParse,
	markAllowsMissing = markAllowsMissing,
	allowsMissing = allowsMissing,
}

local function makeSchema<T>(
	definition: JsonSchema,
	validator: Validator,
	convert: (unknown) -> T
): Schema<T>
	return makeFromSafeParse(definition, validator, function(value: unknown): SafeParseResult<T>
		return runSafeParse(validator, value, convert)
	end)
end

return {
	isSchema = isSchema,
	allowsMissing = allowsMissing,
	runParse = runParse,
	runSafeParse = runSafeParse,
	parseFromSafe = parseFromSafe,
	makeSchema = makeSchema,
	makeFromSafeParse = makeFromSafeParse,
	optional = optional,
	nullable = nullable,
	default = withDefault,
	annotate = annotate,
}
