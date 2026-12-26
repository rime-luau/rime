--!strict

local clone = require("./clone")
local infer = require("./infer")
local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type AnySchema = types.AnySchema
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>

local function isPlainObject(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	for key in pairs(value :: { [any]: any }) do
		if type(key) ~= "string" then
			return false
		end
	end
	return true
end

local function sortedStringKeys(tbl: { [string]: unknown }): { string }
	local keys: { string } = {}
	for key in pairs(tbl) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function createRecord<Key, Value>(key: Key, value: Value): Schema<{ [string]: infer.Infer<Value> }>
	if not schemaBase.isSchema(key) then
		error("record expects a string schema as its key", 2)
	end
	local keySchema = (key :: any) :: AnySchema
	if keySchema.definition.type ~= "string" then
		error("record key must be a string schema", 2)
	end
	if not schemaBase.isSchema(value) then
		error("record expects a schema as its value", 2)
	end
	local valueSchema = (value :: any) :: AnySchema

	local definition: JsonSchema = {
		type = "object",
		propertyNames = clone.cloneValue(keySchema.definition),
		additionalProperties = clone.cloneValue(valueSchema.definition),
	}

	local typeSchemaPath = issue.makeSchemaPath({ "type" })

	local function check(input: unknown): { Issue }
		if not isPlainObject(input) then
			return {
				issue.makeIssue({}, "invalid_type", "type", typeSchemaPath, "must be an object"),
			}
		end

		local tbl = input :: { [string]: unknown }
		local issues: { Issue } = {}
		for _, propKey in ipairs(sortedStringKeys(tbl)) do
			local keyIssues = issue.prefixIssues(
				keySchema:check(propKey),
				{ propKey },
				{ "propertyNames" }
			)
			for _, item in ipairs(keyIssues) do
				table.insert(issues, item)
			end
			local valueIssues = issue.prefixIssues(
				valueSchema:check(tbl[propKey]),
				{ propKey },
				{ "additionalProperties" }
			)
			for _, item in ipairs(valueIssues) do
				table.insert(issues, item)
			end
		end
		return issues
	end

	local function safeParse(input: unknown): SafeParseResult<{ [string]: any }>
		local issues = check(input)
		if #issues > 0 then
			return {
				success = false,
				issues = issues,
			}
		end

		local tbl = input :: { [string]: unknown }
		local out: { [string]: any } = {}
		for propKey, propVal in pairs(tbl) do
			out[propKey] = clone.cloneValue(propVal)
		end
		return {
			success = true,
			data = out,
		}
	end

	return schemaBase.makeFromSafeParse(definition, check, safeParse) :: any
end

return createRecord
