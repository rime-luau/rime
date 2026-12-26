--!strict

local clone = require("./clone")
local infer = require("./infer")
local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type AnySchema = types.AnySchema
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type LooseObjectSchema<T = any> = types.LooseObjectSchema<T>
type ObjectSchema<T = any> = types.ObjectSchema<T>
type ObjectShape = types.ObjectShape
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type WrappedSchema<T> = types.WrappedSchema<T>

type ObjectMode = "strip" | "strict" | "loose"

type ObjectConfig = {
	shape: { [string]: AnySchema },
	keys: { string },
	mode: ObjectMode,
}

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

local function buildDefinition(config: ObjectConfig): JsonSchema
	local properties: { [string]: JsonSchema } = {}
	local required: { string } = {}

	for _, key in ipairs(config.keys) do
		local propSchema = config.shape[key]
		properties[key] = clone.cloneValue(propSchema.definition) :: JsonSchema
		if not schemaBase.allowsMissing(propSchema) then
			table.insert(required, key)
		end
	end

	local def: JsonSchema = {
		type = "object",
		properties = properties,
	}
	if #required > 0 then
		def.required = required
	end
	if config.mode == "strict" then
		def.additionalProperties = false
	end

	return clone.freezeDeep(def)
end

local function appendPrefixed(target: { Issue }, items: { Issue }, key: string): ()
	local prefixed = issue.prefixIssues(items, { key }, { "properties", key })
	for _, item in ipairs(prefixed) do
		table.insert(target, item)
	end
end

local function collectStrictIssues(
	tbl: { [string]: any },
	shape: { [string]: AnySchema },
	issues: { Issue }
): ()
	local unknownKeys: { string } = {}
	for key in pairs(tbl) do
		if shape[key] == nil then
			table.insert(unknownKeys, key)
		end
	end
	table.sort(unknownKeys)

	local schemaPath = issue.makeSchemaPath({ "additionalProperties" })
	for _, key in ipairs(unknownKeys) do
		table.insert(
			issues,
			issue.makeIssue(
				{ key },
				"unrecognized_keys",
				"additionalProperties",
				schemaPath,
				"is not allowed"
			)
		)
	end
end

local function buildObjectSchema(config: ObjectConfig): ObjectSchema
	local frozenDefinition = buildDefinition(config)
	local requiredSchemaPath = issue.makeSchemaPath({ "required" })
	local typeSchemaPath = issue.makeSchemaPath({ "type" })

	local function check(value: unknown): { Issue }
		if not isPlainObject(value) then
			return {
				issue.makeIssue({}, "invalid_type", "type", typeSchemaPath, "must be an object"),
			}
		end

		local tbl = value :: { [string]: any }
		local issues: { Issue } = {}

		for _, key in ipairs(config.keys) do
			local propSchema = config.shape[key]
			local rawVal = tbl[key]
			if rawVal == nil then
				if not schemaBase.allowsMissing(propSchema) then
					table.insert(
						issues,
						issue.makeIssue(
							{ key },
							"invalid_type",
							"required",
							requiredSchemaPath,
							"is required"
						)
					)
				end
			else
				appendPrefixed(issues, propSchema:check(rawVal), key)
			end
		end

		if config.mode == "strict" then
			collectStrictIssues(tbl, config.shape, issues)
		end

		return issues
	end

	local function safeParse(value: unknown): SafeParseResult<{ [string]: any }>
		if not isPlainObject(value) then
			return {
				success = false,
				issues = {
					issue.makeIssue(
						{},
						"invalid_type",
						"type",
						typeSchemaPath,
						"must be an object"
					),
				},
			}
		end

		local tbl = value :: { [string]: any }
		local issues: { Issue } = {}
		local out: { [string]: any } = {}

		for _, key in ipairs(config.keys) do
			local propSchema = config.shape[key]
			local rawVal = tbl[key]
			if rawVal == nil then
				if not schemaBase.allowsMissing(propSchema) then
					table.insert(
						issues,
						issue.makeIssue(
							{ key },
							"invalid_type",
							"required",
							requiredSchemaPath,
							"is required"
						)
					)
				else
					local res = propSchema:safeParse(nil)
					if res.success then
						out[key] = res.data
					else
						appendPrefixed(issues, res.issues, key)
					end
				end
			else
				local res = propSchema:safeParse(rawVal)
				if res.success then
					out[key] = res.data
				else
					appendPrefixed(issues, res.issues, key)
				end
			end
		end

		if config.mode == "strict" then
			collectStrictIssues(tbl, config.shape, issues)
		elseif config.mode == "loose" and #issues == 0 then
			for key, rawVal in pairs(tbl) do
				if config.shape[key] == nil then
					out[key] = clone.cloneValue(rawVal)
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

	local schema: ObjectSchema = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: any, value: unknown): { [string]: any }
			return schemaBase.parseFromSafe(safeParse, value)
		end,
		safeParse = function(_self: any, value: unknown): SafeParseResult<{ [string]: any }>
			return safeParse(value)
		end,
		check = function(_self: any, value: unknown): { Issue }
			return check(value)
		end,
		optional = function(self: ObjectSchema): WrappedSchema<{ [string]: any }?>
			return schemaBase.optional(self)
		end,
		nullable = function(self: ObjectSchema): WrappedSchema<{ [string]: any }?>
			return schemaBase.nullable(self)
		end,
		default = function(
			self: ObjectSchema,
			defaultValue: { [string]: any }
		): Schema<{ [string]: any }>
			return schemaBase.default(self, defaultValue)
		end,
		annotate = function(
			self: ObjectSchema,
			key: string,
			value: unknown
		): Schema<{ [string]: any }>
			return schemaBase.annotate(self, key, value)
		end,
		strict = function(_self: any): ObjectSchema
			return buildObjectSchema({
				shape = config.shape,
				keys = config.keys,
				mode = "strict",
			})
		end,
		loose = function(_self: any): LooseObjectSchema<infer.LooseObject<{ [string]: any }>>
			return buildObjectSchema({
				shape = config.shape,
				keys = config.keys,
				mode = "loose",
			}) :: any
		end,
	})

	return schema
end

local function createObject<Shape>(shape: Shape): ObjectSchema<infer.InferObject<Shape>>
	if type(shape) ~= "table" then
		error("object expects a table mapping string keys to schemas", 2)
	end

	local copiedShape: { [string]: AnySchema } = {}
	local keys: { string } = {}
	for key, propSchema in pairs(shape :: { [any]: any }) do
		if type(key) ~= "string" then
			error("object shape keys must be strings", 2)
		end
		if not schemaBase.isSchema(propSchema) then
			error('object property "' .. key .. '" must be a schema', 2)
		end
		copiedShape[key] = propSchema
		table.insert(keys, key)
	end
	table.sort(keys)

	return buildObjectSchema({
		shape = copiedShape,
		keys = keys,
		mode = "strip",
	}) :: any
end

return createObject
