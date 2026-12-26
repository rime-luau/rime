--!strict

local clone = require("./clone")
local infer = require("./infer")
local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type ArraySchema<T> = types.ArraySchema<T>
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type SchemaLike<T> = types.SchemaLike<T>
type WrappedSchema<T> = types.WrappedSchema<T>

type ArrayConfig<T> = {
	item: SchemaLike<T>,
	minItems: number?,
	maxItems: number?,
}

local ITEMS_PREFIX = { "items" }

local function assertNonNegativeInteger(value: unknown, methodName: string): number
	if
		type(value) ~= "number"
		or value ~= value
		or value == math.huge
		or value == -math.huge
		or value < 0
		or math.floor(value) ~= value
	then
		error(methodName .. " expects a non-negative integer", 3)
	end
	return value
end

local function formatItems(count: number): string
	if count == 1 then
		return "1 item"
	end
	return tostring(count) .. " items"
end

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

local function buildDefinition<T>(config: ArrayConfig<T>): JsonSchema
	local def: JsonSchema = {
		type = "array",
		items = clone.cloneValue(config.item.definition),
	}
	if config.minItems ~= nil then
		def.minItems = config.minItems
	end
	if config.maxItems ~= nil then
		def.maxItems = config.maxItems
	end

	return clone.freezeDeep(def)
end

local function buildArraySchema<T>(config: ArrayConfig<T>): ArraySchema<T>
	local frozenDefinition = buildDefinition(config)
	local typeSchemaPath = issue.makeSchemaPath({ "type" })
	local minSchemaPath = issue.makeSchemaPath({ "minItems" })
	local maxSchemaPath = issue.makeSchemaPath({ "maxItems" })

	local function appendLengthIssues(count: number, issues: { Issue }): ()
		if config.minItems ~= nil and count < config.minItems then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_small",
					"minItems",
					minSchemaPath,
					"must contain at least " .. formatItems(config.minItems)
				)
			)
		end

		if config.maxItems ~= nil and count > config.maxItems then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_big",
					"maxItems",
					maxSchemaPath,
					"must contain at most " .. formatItems(config.maxItems)
				)
			)
		end
	end

	local function check(value: unknown): { Issue }
		local count, errRule = inspectArray(value)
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

		local tbl = value :: { [number]: unknown }
		local issues: { Issue } = {}
		appendLengthIssues(count, issues)

		for idx = 1, count do
			local childIssues = config.item:check(tbl[idx])
			local prefixed = issue.prefixIssues(childIssues, { idx }, ITEMS_PREFIX)
			for _, itemIssue in ipairs(prefixed) do
				table.insert(issues, itemIssue)
			end
		end

		return issues
	end

	local function safeParse(value: unknown): SafeParseResult<{ T }>
		local count, errRule = inspectArray(value)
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

		local tbl = value :: { [number]: unknown }
		local issues: { Issue } = {}
		appendLengthIssues(count, issues)

		local out: { T } = {}
		for idx = 1, count do
			local res = config.item:safeParse(tbl[idx])
			if res.success then
				out[idx] = res.data
			else
				local prefixed = issue.prefixIssues(res.issues, { idx }, ITEMS_PREFIX)
				for _, itemIssue in ipairs(prefixed) do
					table.insert(issues, itemIssue)
				end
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

	local schema: ArraySchema<T> = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: any, value: unknown): { T }
			return schemaBase.parseFromSafe(safeParse, value)
		end,
		safeParse = function(_self: any, value: unknown): SafeParseResult<{ T }>
			return safeParse(value)
		end,
		check = function(_self: any, value: unknown): { Issue }
			return check(value)
		end,
		optional = function(self: ArraySchema<T>): WrappedSchema<{ T }?>
			return schemaBase.optional(self)
		end,
		nullable = function(self: ArraySchema<T>): WrappedSchema<{ T }?>
			return schemaBase.nullable(self)
		end,
		default = function(self: ArraySchema<T>, defaultValue: { T }): Schema<{ T }>
			return schemaBase.default(self, defaultValue)
		end,
		annotate = function(self: ArraySchema<T>, key: string, value: unknown): Schema<{ T }>
			return schemaBase.annotate(self, key, value)
		end,
		min = function(_self: any, count: number): ArraySchema<T>
			local bound = assertNonNegativeInteger(count, "min")
			local nextMin: number? = if config.minItems ~= nil
				then math.max(config.minItems, bound)
				else bound
			local nextConfig: ArrayConfig<T> = {
				item = config.item,
				minItems = nextMin,
				maxItems = config.maxItems,
			}
			return buildArraySchema(nextConfig)
		end,
		max = function(_self: any, count: number): ArraySchema<T>
			local bound = assertNonNegativeInteger(count, "max")
			local nextMax: number? = if config.maxItems ~= nil
				then math.min(config.maxItems, bound)
				else bound
			local nextConfig: ArrayConfig<T> = {
				item = config.item,
				minItems = config.minItems,
				maxItems = nextMax,
			}
			return buildArraySchema(nextConfig)
		end,
		length = function(_self: any, exact: number): ArraySchema<T>
			local bound = assertNonNegativeInteger(exact, "length")
			local nextMin: number? = if config.minItems ~= nil
				then math.max(config.minItems, bound)
				else bound
			local nextMax: number? = if config.maxItems ~= nil
				then math.min(config.maxItems, bound)
				else bound
			local nextConfig: ArrayConfig<T> = {
				item = config.item,
				minItems = nextMin,
				maxItems = nextMax,
			}
			return buildArraySchema(nextConfig)
		end,
		nonempty = function(_self: any): ArraySchema<T>
			local nextMin: number? = if config.minItems ~= nil
				then math.max(config.minItems, 1)
				else 1
			local nextConfig: ArrayConfig<T> = {
				item = config.item,
				minItems = nextMin,
				maxItems = config.maxItems,
			}
			return buildArraySchema(nextConfig)
		end,
	})

	return schema
end

local function createArray<Item>(item: Item): ArraySchema<infer.Infer<Item>>
	if not schemaBase.isSchema(item) then
		error("array expects an item schema", 2)
	end
	local initialConfig: ArrayConfig<any> = {
		item = item :: any,
		minItems = nil,
		maxItems = nil,
	}
	return buildArraySchema(initialConfig) :: any
end

return createArray
