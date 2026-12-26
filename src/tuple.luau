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

local function inspectArray(value: unknown): (number?, string?)
	if type(value) ~= "table" then
		return nil, "must be an array"
	end

	local count = 0
	local maxIndex = 0
	local hasNonIndexKey = false

	for key in pairs(value :: { [any]: any }) do
		if type(key) == "number" and key >= 1 and math.floor(key) == key and key ~= math.huge then
			count += 1
			if key > maxIndex then
				maxIndex = key
			end
		else
			hasNonIndexKey = true
		end
	end

	if hasNonIndexKey then
		return nil, "must be an array"
	end
	if count < maxIndex then
		return nil, "must be a contiguous array without holes"
	end
	return count, nil
end

local function createTuple<Items, Rest>(items: Items, rest: Rest?): Schema<{ infer.InferTuple<Items, Rest> }>
	if type(items) ~= "table" then
		error("tuple expects a list of item schemas", 2)
	end

	local itemCount = 0
	local maxIndex = 0
	for key in pairs(items :: { [any]: any }) do
		if type(key) ~= "number" or key < 1 or math.floor(key) ~= key or key == math.huge then
			error("tuple expects a contiguous list of item schemas", 2)
		end
		itemCount += 1
		if key > maxIndex then
			maxIndex = key
		end
	end
	if itemCount < maxIndex then
		error("tuple expects a contiguous list of item schemas", 2)
	end

	local rawItems = items :: { [number]: any }
	local itemSchemas: { AnySchema } = {}
	local prefixItems: { JsonSchema } = {}
	for idx = 1, itemCount do
		local itemSchema = rawItems[idx]
		if not schemaBase.isSchema(itemSchema) then
			error("tuple item " .. tostring(idx) .. " must be a schema", 2)
		end
		itemSchemas[idx] = itemSchema
		prefixItems[idx] = clone.cloneValue(itemSchema.definition) :: JsonSchema
	end

	local restSchema: AnySchema? = nil
	if rest ~= nil then
		if not schemaBase.isSchema(rest) then
			error("tuple rest must be a schema", 2)
		end
		restSchema = (rest :: any) :: AnySchema
	end

	local definition: JsonSchema = {
		type = "array",
		prefixItems = prefixItems,
		items = if restSchema ~= nil then clone.cloneValue(restSchema.definition) else false,
	}

	local typeSchemaPath = issue.makeSchemaPath({ "type" })
	local itemsSchemaPath = issue.makeSchemaPath({ "items" })

	local function check(input: unknown): { Issue }
		local count, errRule = inspectArray(input)
		if count == nil then
			return {
				issue.makeIssue(
					{},
					"invalid_type",
					"type",
					typeSchemaPath,
					errRule or "must be an array"
				),
			}
		end

		local tbl = input :: { [number]: unknown }
		local issues: { Issue } = {}
		local limit = math.min(count, itemCount)

		for idx = 1, limit do
			local prefixed = issue.prefixIssues(
				itemSchemas[idx]:check(tbl[idx]),
				{ idx },
				{ "prefixItems", tostring(idx - 1) }
			)
			for _, item in ipairs(prefixed) do
				table.insert(issues, item)
			end
		end

		for idx = itemCount + 1, count do
			local rest = restSchema
			if rest ~= nil then
				local prefixed = issue.prefixIssues(rest:check(tbl[idx]), { idx }, { "items" })
				for _, item in ipairs(prefixed) do
					table.insert(issues, item)
				end
			else
				table.insert(
					issues,
					issue.makeIssue(
						{ idx },
						"invalid_type",
						"items",
						itemsSchemaPath,
						"is not allowed"
					)
				)
			end
		end

		return issues
	end

	local function safeParse(input: unknown): SafeParseResult<{ any }>
		local count, errRule = inspectArray(input)
		if count == nil then
			return {
				success = false,
				issues = {
					issue.makeIssue(
						{},
						"invalid_type",
						"type",
						typeSchemaPath,
						errRule or "must be an array"
					),
				},
			}
		end

		local tbl = input :: { [number]: unknown }
		local issues: { Issue } = {}
		local out: { any } = {}
		local limit = math.min(count, itemCount)

		for idx = 1, limit do
			local res = itemSchemas[idx]:safeParse(tbl[idx])
			if res.success then
				out[idx] = res.data
			else
				local prefixed = issue.prefixIssues(
					res.issues,
					{ idx },
					{ "prefixItems", tostring(idx - 1) }
				)
				for _, item in ipairs(prefixed) do
					table.insert(issues, item)
				end
			end
		end

		for idx = itemCount + 1, count do
			local rest = restSchema
			if rest ~= nil then
				local res = rest:safeParse(tbl[idx])
				if res.success then
					out[idx] = res.data
				else
					local prefixed = issue.prefixIssues(res.issues, { idx }, { "items" })
					for _, item in ipairs(prefixed) do
						table.insert(issues, item)
					end
				end
			else
				table.insert(
					issues,
					issue.makeIssue(
						{ idx },
						"invalid_type",
						"items",
						itemsSchemaPath,
						"is not allowed"
					)
				)
			end
		end

		if #issues > 0 then
			return {
				success = false,
				issues = issues,
			}
		end

		return {
			success = true,
			data = out,
		}
	end

	return schemaBase.makeFromSafeParse(definition, check, safeParse) :: any
end

return createTuple
