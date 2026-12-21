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

local function createUnion<Options>(options: Options): Schema<infer.InferUnion<Options>>
	if type(options) ~= "table" then
		error("union expects a non-empty list of schemas", 2)
	end

	local count = 0
	local maxIndex = 0
	for key in pairs(options :: { [any]: any }) do
		if type(key) ~= "number" or key < 1 or math.floor(key) ~= key or key == math.huge then
			error("union expects a contiguous list of schemas", 2)
		end
		count += 1
		if key > maxIndex then
			maxIndex = key
		end
	end

	if count == 0 or count < maxIndex then
		error("union expects a non-empty contiguous list of schemas", 2)
	end

	local copiedOptions: { AnySchema } = {}
	local anyOf: { JsonSchema } = {}
	local rawOptions = options :: { [number]: any }
	for idx = 1, count do
		local option = rawOptions[idx]
		if not schemaBase.isSchema(option) then
			error("union option " .. tostring(idx) .. " must be a schema", 2)
		end
		copiedOptions[idx] = option
		anyOf[idx] = clone.cloneValue(option.definition) :: JsonSchema
	end

	local unionSchemaPath = issue.makeSchemaPath({ "anyOf" })

	local function check(value: unknown): { Issue }
		local branchErrors: { { Issue } } = {}
		for idx, option in ipairs(copiedOptions) do
			local childIssues = option:check(value)
			if #childIssues == 0 then
				return {}
			end
			branchErrors[idx] = issue.prefixIssues(childIssues, {}, { "anyOf", tostring(idx - 1) })
		end

		return {
			issue.makeIssue(
				{},
				"invalid_union",
				"anyOf",
				unionSchemaPath,
				"did not match any union option",
				branchErrors
			),
		}
	end

	local function safeParse(value: unknown): SafeParseResult<any>
		local branchErrors: { { Issue } } = {}
		for idx, option in ipairs(copiedOptions) do
			local res = option:safeParse(value)
			if res.success then
				return res
			end
			branchErrors[idx] = issue.prefixIssues(res.issues, {}, { "anyOf", tostring(idx - 1) })
		end

		return {
			success = false,
			issues = {
				issue.makeIssue(
					{},
					"invalid_union",
					"anyOf",
					unionSchemaPath,
					"did not match any union option",
					branchErrors
				),
			},
		}
	end

	return schemaBase.makeFromSafeParse({ anyOf = anyOf }, check, safeParse)
end

return createUnion
