--!strict

local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type LiteralValue = types.LiteralValue
type Schema<T> = types.Schema<T>

local function formatLiteral(value: LiteralValue): string
	if type(value) == "string" then
		return string.format("%q", value)
	elseif value == nil then
		return "null"
	end
	return tostring(value)
end

local function createLiteral<T>(expected: T): Schema<T>
	local expectedType = type(expected)
	if expectedType == "number" then
		local num = expected :: any
		if num ~= num or num == math.huge or num == -math.huge then
			error("literal expects a finite number, string, boolean, or nil", 2)
		end
	elseif expectedType ~= "string" and expectedType ~= "boolean" and expectedType ~= "nil" then
		error("literal expects a string, finite number, boolean, or nil", 2)
	end

	-- Luau tables cannot store a nil field under "const", so a nil literal uses type = "null".
	local definition: JsonSchema = if expected == nil
		then { type = "null" }
		else { const = expected }
	local keyword = if expected == nil then "type" else "const"
	local schemaPath = issue.makeSchemaPath({ keyword })
	local label = formatLiteral(expected :: any)

	return schemaBase.makeSchema(definition, function(value: unknown): { Issue }
		if value ~= expected or type(value) ~= expectedType then
			return {
				issue.makeIssue({}, "invalid_literal", keyword, schemaPath, "must equal " .. label),
			}
		end
		return {}
	end, function(value: unknown): T
		return value :: T
	end)
end

return createLiteral
