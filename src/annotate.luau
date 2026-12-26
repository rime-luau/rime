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

-- OpenAPI's "x-" convention: kept on `definition`, emitted unchanged, never checked.
local function createAnnotate<T>(
	inner: SchemaLike<T>,
	key: string,
	value: unknown,
	hooks: SchemaHooks
): Schema<T>
	if type(key) ~= "string" or string.sub(key, 1, 2) ~= "x-" then
		error('annotate expects a key starting with "x-"', 3)
	end

	local definition = clone.cloneValue(inner.definition) :: JsonSchema
	definition[key] = clone.cloneValue(value)

	local function check(input: unknown): { Issue }
		return inner:check(input)
	end

	local function safeParse(input: unknown): SafeParseResult<T>
		return inner:safeParse(input)
	end

	local wrapped = hooks.makeFromSafeParse(definition, check, safeParse) :: any
	if hooks.allowsMissing(inner) then
		hooks.markAllowsMissing(wrapped)
	end
	return wrapped :: Schema<T>
end

return createAnnotate
