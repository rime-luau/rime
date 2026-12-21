--!strict

local clone = require("./clone")
local issue = require("./issue")
local optionalModule = require("./optional")
local types = require("./types")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type SchemaHooks = optionalModule.SchemaHooks
type SchemaLike<T> = types.SchemaLike<T>
type WrappedSchema<T> = types.WrappedSchema<T>

local NULL_BRANCH_PREFIX = { "anyOf", "0" }

local function createNullable<T>(inner: SchemaLike<T>, hooks: SchemaHooks): WrappedSchema<T?>
	local definition: JsonSchema = {
		anyOf = {
			clone.cloneValue(inner.definition),
			{ type = "null" },
		},
	}

	local function check(value: unknown): { Issue }
		if value == nil then
			return {}
		end
		return issue.prefixIssues(inner:check(value), {}, NULL_BRANCH_PREFIX)
	end

	local function safeParse(value: unknown): SafeParseResult<T?>
		if value == nil then
			return {
				success = true,
				data = nil,
			}
		end
		local res = inner:safeParse(value)
		if res.success then
			return res :: SafeParseResult<T?>
		end
		return {
			success = false,
			issues = issue.prefixIssues(res.issues, {}, NULL_BRANCH_PREFIX),
		}
	end

	local wrapped = hooks.makeFromSafeParse(definition, check, safeParse) :: any
	if hooks.allowsMissing(inner) then
		hooks.markAllowsMissing(wrapped)
	end
	return wrapped :: WrappedSchema<T?>
end

return createNullable
