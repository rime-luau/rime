--!strict

local clone = require("./clone")
local issue = require("./issue")
local types = require("./types")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>

export type Validator = (value: unknown) -> { Issue }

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

local function makeSchema<T>(
	definition: JsonSchema,
	validator: Validator,
	convert: (unknown) -> T
): Schema<T>
	local frozenDefinition = clone.freezeDeep(clone.cloneValue(definition) :: JsonSchema)

	local schema = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: Schema<T>, value: unknown): T
			return runParse(validator, value, convert)
		end,
		safeParse = function(_self: Schema<T>, value: unknown): SafeParseResult<T>
			return runSafeParse(validator, value, convert)
		end,
		check = function(_self: Schema<T>, value: unknown): { Issue }
			return validator(value)
		end,
	})

	return schema
end

return {
	runParse = runParse,
	runSafeParse = runSafeParse,
	makeSchema = makeSchema,
}
