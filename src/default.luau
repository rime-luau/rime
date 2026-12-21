--!strict

local clone = require("./clone")
local optionalModule = require("./optional")
local types = require("./types")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type SchemaHooks = optionalModule.SchemaHooks
type SchemaLike<T> = types.SchemaLike<T>

local function createDefault<T>(inner: SchemaLike<T>, defaultValue: T, hooks: SchemaHooks): Schema<T>
	local storedDefault = clone.cloneValue(defaultValue)
	local definition = clone.cloneValue(inner.definition) :: JsonSchema
	if storedDefault ~= nil then
		definition.default = clone.cloneValue(storedDefault)
	end

	local function check(value: unknown): { Issue }
		if value == nil then
			return {}
		end
		return inner:check(value)
	end

	local function safeParse(value: unknown): SafeParseResult<T>
		if value == nil then
			return {
				success = true,
				data = clone.cloneValue(storedDefault) :: T,
			}
		end
		return inner:safeParse(value)
	end

	local wrapped = hooks.makeFromSafeParse(definition, check, safeParse)
	hooks.markAllowsMissing(wrapped)
	return wrapped
end

return createDefault
