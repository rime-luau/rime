--!strict

local clone = require("./clone")
local issue = require("./issue")
local schemaBase = require("./schema")
local types = require("./types")

type Issue = types.Issue
type JsonSchema = types.JsonSchema
type NumberSchema = types.NumberSchema
type SafeParseResult<T> = types.SafeParseResult<T>
type Schema<T> = types.Schema<T>
type WrappedSchema<T> = types.WrappedSchema<T>

type NumberConfig = {
	isInteger: boolean,
	minimum: number?,
	maximum: number?,
	exclusiveMinimum: number?,
	exclusiveMaximum: number?,
	multiples: { number },
}

local function isFiniteNumber(value: unknown): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function assertFiniteNumber(value: unknown, methodName: string): number
	if not isFiniteNumber(value) then
		error(methodName .. " expects a finite number", 3)
	end
	return value :: number
end

local function decimalPlaces(num: number): number
	local formatted = string.format("%.15g", math.abs(num))
	local mantissa, expStr = string.match(formatted, "^([^eE]+)[eE]([+-]?%d+)$")
	local exp = if expStr ~= nil then (tonumber(expStr) or 0) else 0
	local base = mantissa or formatted
	local frac = string.match(base, "%.(%d+)$")
	local fracLen = if frac ~= nil then #frac else 0
	return math.max(0, fracLen - exp)
end

local function isMultipleOf(value: number, step: number): boolean
	if value == 0 then
		return true
	end

	local places = math.max(decimalPlaces(value), decimalPlaces(step))
	if places == 0 then
		return (value % step) == 0
	end

	local factor = 10 ^ places
	local scaledValue = math.floor(math.abs(value) * factor + 0.5)
	local scaledStep = math.floor(step * factor + 0.5)
	if scaledStep > 0 and scaledValue <= 9007199254740991 and scaledStep <= 9007199254740991 then
		return (scaledValue % scaledStep) == 0
	end

	local quotient = value / step
	if not isFiniteNumber(quotient) then
		return false
	end
	local nearest = math.floor(quotient + 0.5)
	if nearest == 0 then
		return false
	end
	return math.abs(quotient - nearest) <= 1e-9
end

local function buildDefinition(config: NumberConfig): JsonSchema
	local def: JsonSchema = {
		type = if config.isInteger then "integer" else "number",
	}
	if config.minimum ~= nil then
		def.minimum = config.minimum
	end
	if config.maximum ~= nil then
		def.maximum = config.maximum
	end
	if config.exclusiveMinimum ~= nil then
		def.exclusiveMinimum = config.exclusiveMinimum
	end
	if config.exclusiveMaximum ~= nil then
		def.exclusiveMaximum = config.exclusiveMaximum
	end

	local multipleCount = #config.multiples
	if multipleCount == 1 then
		def.multipleOf = config.multiples[1]
	elseif multipleCount > 1 then
		local allOf: { JsonSchema } = {}
		for idx, step in ipairs(config.multiples) do
			allOf[idx] = { multipleOf = step }
		end
		def.allOf = allOf
	end

	return clone.freezeDeep(def)
end

local function buildNumberSchema(config: NumberConfig): NumberSchema
	local frozenDefinition = buildDefinition(config)

	local function validate(value: unknown): { Issue }
		if not isFiniteNumber(value) then
			local rule = if config.isInteger
				then "must be an integer"
				elseif type(value) == "number" then "must be a finite number"
				else "must be a number"
			return {
				issue.makeIssue({}, "invalid_type", "type", issue.makeSchemaPath({ "type" }), rule),
			}
		end

		local num = value :: number
		local issues: { Issue } = {}

		if config.isInteger and math.floor(num) ~= num then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"invalid_type",
					"type",
					issue.makeSchemaPath({ "type" }),
					"must be an integer"
				)
			)
		end

		if config.minimum ~= nil and num < config.minimum then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_small",
					"minimum",
					issue.makeSchemaPath({ "minimum" }),
					"must be at least " .. tostring(config.minimum)
				)
			)
		end

		if config.maximum ~= nil and num > config.maximum then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_big",
					"maximum",
					issue.makeSchemaPath({ "maximum" }),
					"must be at most " .. tostring(config.maximum)
				)
			)
		end

		if config.exclusiveMinimum ~= nil and num <= config.exclusiveMinimum then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_small",
					"exclusiveMinimum",
					issue.makeSchemaPath({ "exclusiveMinimum" }),
					"must be greater than " .. tostring(config.exclusiveMinimum)
				)
			)
		end

		if config.exclusiveMaximum ~= nil and num >= config.exclusiveMaximum then
			table.insert(
				issues,
				issue.makeIssue(
					{},
					"too_big",
					"exclusiveMaximum",
					issue.makeSchemaPath({ "exclusiveMaximum" }),
					"must be less than " .. tostring(config.exclusiveMaximum)
				)
			)
		end

		local multipleCount = #config.multiples
		for idx, step in ipairs(config.multiples) do
			if not isMultipleOf(num, step) then
				local pointer = if multipleCount == 1
					then issue.makeSchemaPath({ "multipleOf" })
					else issue.makeSchemaPath({ "allOf", tostring(idx - 1), "multipleOf" })
				table.insert(
					issues,
					issue.makeIssue(
						{},
						"not_multiple_of",
						"multipleOf",
						pointer,
						"must be a multiple of " .. tostring(step)
					)
				)
			end
		end

		return issues
	end

	local function toNumber(value: unknown): number
		return value :: number
	end

	local schema: NumberSchema = table.freeze({
		definition = frozenDefinition,
		parse = function(_self: NumberSchema, value: unknown): number
			return schemaBase.runParse(validate, value, toNumber)
		end,
		safeParse = function(_self: NumberSchema, value: unknown): SafeParseResult<number>
			return schemaBase.runSafeParse(validate, value, toNumber)
		end,
		check = function(_self: NumberSchema, value: unknown): { Issue }
			return validate(value)
		end,
		optional = function(self: NumberSchema): WrappedSchema<number?>
			return schemaBase.optional(self)
		end,
		nullable = function(self: NumberSchema): WrappedSchema<number?>
			return schemaBase.nullable(self)
		end,
		default = function(self: NumberSchema, defaultValue: number): Schema<number>
			return schemaBase.default(self, defaultValue)
		end,
		annotate = function(self: NumberSchema, key: string, value: unknown): Schema<number>
			return schemaBase.annotate(self, key, value)
		end,
		min = function(_self: NumberSchema, minimum: number): NumberSchema
			local bound = assertFiniteNumber(minimum, "min")
			local nextMin = if config.minimum ~= nil then math.max(config.minimum, bound) else bound
			return buildNumberSchema({
				isInteger = config.isInteger,
				minimum = nextMin,
				maximum = config.maximum,
				exclusiveMinimum = config.exclusiveMinimum,
				exclusiveMaximum = config.exclusiveMaximum,
				multiples = config.multiples,
			})
		end,
		max = function(_self: NumberSchema, maximum: number): NumberSchema
			local bound = assertFiniteNumber(maximum, "max")
			local nextMax = if config.maximum ~= nil then math.min(config.maximum, bound) else bound
			return buildNumberSchema({
				isInteger = config.isInteger,
				minimum = config.minimum,
				maximum = nextMax,
				exclusiveMinimum = config.exclusiveMinimum,
				exclusiveMaximum = config.exclusiveMaximum,
				multiples = config.multiples,
			})
		end,
		gt = function(_self: NumberSchema, exclusiveMinimum: number): NumberSchema
			local bound = assertFiniteNumber(exclusiveMinimum, "gt")
			local nextGt = if config.exclusiveMinimum ~= nil
				then math.max(config.exclusiveMinimum, bound)
				else bound
			return buildNumberSchema({
				isInteger = config.isInteger,
				minimum = config.minimum,
				maximum = config.maximum,
				exclusiveMinimum = nextGt,
				exclusiveMaximum = config.exclusiveMaximum,
				multiples = config.multiples,
			})
		end,
		lt = function(_self: NumberSchema, exclusiveMaximum: number): NumberSchema
			local bound = assertFiniteNumber(exclusiveMaximum, "lt")
			local nextLt = if config.exclusiveMaximum ~= nil
				then math.min(config.exclusiveMaximum, bound)
				else bound
			return buildNumberSchema({
				isInteger = config.isInteger,
				minimum = config.minimum,
				maximum = config.maximum,
				exclusiveMinimum = config.exclusiveMinimum,
				exclusiveMaximum = nextLt,
				multiples = config.multiples,
			})
		end,
		int = function(_self: NumberSchema): NumberSchema
			return buildNumberSchema({
				isInteger = true,
				minimum = config.minimum,
				maximum = config.maximum,
				exclusiveMinimum = config.exclusiveMinimum,
				exclusiveMaximum = config.exclusiveMaximum,
				multiples = config.multiples,
			})
		end,
		multipleOf = function(_self: NumberSchema, step: number): NumberSchema
			local bound = assertFiniteNumber(step, "multipleOf")
			if bound <= 0 then
				error("multipleOf expects a number greater than 0", 2)
			end
			local nextMultiples: { number } = {}
			for idx, existing in ipairs(config.multiples) do
				nextMultiples[idx] = existing
			end
			table.insert(nextMultiples, bound)
			return buildNumberSchema({
				isInteger = config.isInteger,
				minimum = config.minimum,
				maximum = config.maximum,
				exclusiveMinimum = config.exclusiveMinimum,
				exclusiveMaximum = config.exclusiveMaximum,
				multiples = nextMultiples,
			})
		end,
	})

	return schema
end

local function createNumber(): NumberSchema
	return buildNumberSchema({
		isInteger = false,
		minimum = nil,
		maximum = nil,
		exclusiveMinimum = nil,
		exclusiveMaximum = nil,
		multiples = {},
	})
end

local function createInteger(): NumberSchema
	return buildNumberSchema({
		isInteger = true,
		minimum = nil,
		maximum = nil,
		exclusiveMinimum = nil,
		exclusiveMaximum = nil,
		multiples = {},
	})
end

return {
	number = createNumber,
	integer = createInteger,
}
