--!strict

local clone = require("./clone")
local types = require("./types")

type AnySchema = types.AnySchema
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type SchemaLike<T> = types.SchemaLike<T>
type WrappedSchema<T> = types.WrappedSchema<T>

export type SchemaHooks = {
	makeFromSafeParse: <T>(
		definition: JsonSchema,
		checkFn: (value: unknown) -> { Issue },
		safeParseFn: (value: unknown) -> SafeParseResult<T>
	) -> Schema<T>,
	markAllowsMissing: (schema: AnySchema) -> (),
	allowsMissing: (schema: AnySchema) -> boolean,
}

local function createOptional<T>(inner: SchemaLike<T>, hooks: SchemaHooks): WrappedSchema<T?>
	local definition = clone.cloneValue(inner.definition) :: JsonSchema

	local function check(value: unknown): { Issue }
		if value == nil then
			return {}
		end
		return inner:check(value)
	end

	local function safeParse(value: unknown): SafeParseResult<T?>
		if value == nil then
			return {
				success = true,
				data = nil,
			}
		end
		return inner:safeParse(value) :: SafeParseResult<T?>
	end

	local wrapped = hooks.makeFromSafeParse(definition, check, safeParse) :: any
	hooks.markAllowsMissing(wrapped)
	return wrapped :: WrappedSchema<T?>
end

return createOptional
