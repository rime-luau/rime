--!strict

local clone = require("./clone")
local issue = require("./issue")
local regexMatcher = require("./regex_matcher")
local schemaBase = require("./schema")
local types = require("./types")

type CompiledRegex = regexMatcher.CompiledRegex
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type StringSchema = types.StringSchema
type WrappedSchema<T> = types.WrappedSchema<T>

type StringConfig = {
	minLength: number?,
	maxLength: number?,
	patterns: { CompiledRegex },
}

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

local function formatCharacters(count: number): string
	if count == 1 then
		return "1 character"
	end
	return tostring(count) .. " characters"
end

local function buildDefinition(config: StringConfig): JsonSchema
	local def: JsonSchema = {
		type = "string",
	}
	if config.minLength ~= nil then
		def.minLength = config.minLength
	end
	if config.maxLength ~= nil then
		def.maxLength = config.maxLength
	end

	local patternCount = #config.patterns
	if patternCount == 1 then
		def.pattern = config.patterns[1].pattern
	elseif patternCount > 1 then
		local allOf: { JsonSchema } = {}
		for idx, compiled in ipairs(config.patterns) do
			allOf[idx] = { pattern = compiled.pattern }
		end
		def.allOf = allOf
	end

	return clone.freezeDeep(def)
end

local function buildStringSchema(config: StringConfig): StringSchema
	local frozenDefinition = buildDefinition(config)

	local function validate(value: unknown): { Issue }
		if type(value) ~= "string" then
			return {
				issue.makeIssue(
					{},
					"invalid_type",
					"type",
					issue.makeSchemaPath({ "type" }),
					"must be a string"
				),
			}
		end

		local issues: { Issue } = {}
		local charLength = utf8.len(value) or #value

		if config.minLength ~= nil and charLength < config.minLength then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_small",
					"minLength",
					issue.makeSchemaPath({ "minLength" }),
					"must be at least " .. formatCharacters(config.minLength)
				)
			)
		end

		if config.maxLength ~= nil and charLength > config.maxLength then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_big",
					"maxLength",
					issue.makeSchemaPath({ "maxLength" }),
					"must be at most " .. formatCharacters(config.maxLength)
				)
			)
		end

		local patternCount = #config.patterns
		for idx, compiled in ipairs(config.patterns) do
			if not regexMatcher.test(compiled, value) then
				local pointer = if patternCount == 1
					then issue.makeSchemaPath({ "pattern" })
					else issue.makeSchemaPath({ "allOf", tostring(idx - 1), "pattern" })
				table.insert(
					issues,
					issue.makeIssue(
						{},
						"invalid_string",
						"pattern",
						pointer,
						"must match pattern /" .. compiled.pattern .. "/"
					)
				)
			end
		end

		return issues
	end

	local function toString(value: unknown): string
		return value :: string
	end

	local schema: StringSchema = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: StringSchema, value: unknown): string
			return schemaBase.runParse(validate, value, toString)
		end,
		safeParse = function(_self: StringSchema, value: unknown): SafeParseResult<string>
			return schemaBase.runSafeParse(validate, value, toString)
		end,
		check = function(_self: StringSchema, value: unknown): { Issue }
			return validate(value)
		end,
		optional = function(self: StringSchema): WrappedSchema<string?>
			return schemaBase.optional(self)
		end,
		nullable = function(self: StringSchema): WrappedSchema<string?>
			return schemaBase.nullable(self)
		end,
		default = function(self: StringSchema, defaultValue: string): Schema<string>
			return schemaBase.default(self, defaultValue)
		end,
		annotate = function(self: StringSchema, key: string, value: unknown): Schema<string>
			return schemaBase.annotate(self, key, value)
		end,
		min = function(_self: StringSchema, length: number): StringSchema
			local bound = assertNonNegativeInteger(length, "min")
			local nextMin = if config.minLength ~= nil
				then math.max(config.minLength, bound)
				else bound
			return buildStringSchema({
				minLength = nextMin,
				maxLength = config.maxLength,
				patterns = config.patterns,
			})
		end,
		max = function(_self: StringSchema, length: number): StringSchema
			local bound = assertNonNegativeInteger(length, "max")
			local nextMax = if config.maxLength ~= nil
				then math.min(config.maxLength, bound)
				else bound
			return buildStringSchema({
				minLength = config.minLength,
				maxLength = nextMax,
				patterns = config.patterns,
			})
		end,
		length = function(_self: StringSchema, exact: number): StringSchema
			local bound = assertNonNegativeInteger(exact, "length")
			local nextMin = if config.minLength ~= nil
				then math.max(config.minLength, bound)
				else bound
			local nextMax = if config.maxLength ~= nil
				then math.min(config.maxLength, bound)
				else bound
			return buildStringSchema({
				minLength = nextMin,
				maxLength = nextMax,
				patterns = config.patterns,
			})
		end,
		regex = function(_self: StringSchema, pattern: string): StringSchema
			local compiled = regexMatcher.compile(pattern)
			local nextPatterns: { CompiledRegex } = {}
			for idx, existing in ipairs(config.patterns) do
				nextPatterns[idx] = existing
			end
			table.insert(nextPatterns, compiled)
			return buildStringSchema({
				minLength = config.minLength,
				maxLength = config.maxLength,
				patterns = nextPatterns,
			})
		end,
	})

	return schema
end

local function createString(): StringSchema
	return buildStringSchema({
		minLength = nil,
		maxLength = nil,
		patterns = {},
	})
end

return createString
