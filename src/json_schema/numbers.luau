--!strict

local context = require("./context")
local issue = require("../issue")
local types = require("../types")
local value = require("./value")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type Issue = types.Issue
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

local function decimalPlaces(num: number): number
	local formatted = string.format("%.15g", math.abs(num))
	local mantissa, expStr = string.match(formatted, "^([^eE]+)[eE]([+-]?%d+)$")
	local exp = if expStr ~= nil then (tonumber(expStr) or 0) else 0
	local base = mantissa or formatted
	local frac = string.match(base, "%.(%d+)$")
	local fracLen = if frac ~= nil then #frac else 0
	return math.max(0, fracLen - exp)
end

local function isMultipleOf(num: number, step: number): boolean
	if num == 0 then
		return true
	end

	local places = math.max(decimalPlaces(num), decimalPlaces(step))
	if places == 0 then
		return (num % step) == 0
	end

	local factor = 10 ^ places
	local scaledValue = math.floor(math.abs(num) * factor + 0.5)
	local scaledStep = math.floor(step * factor + 0.5)
	if scaledStep > 0 and scaledValue <= 9007199254740991 and scaledStep <= 9007199254740991 then
		return (scaledValue % scaledStep) == 0
	end

	local quotient = num / step
	if not value.isFiniteNumber(quotient) then
		return false
	end
	local nearest = math.floor(quotient + 0.5)
	if nearest == 0 then
		return false
	end
	return math.abs(quotient - nearest) <= 1e-9
end

local function compileNumbers(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local minimum: number? = nil
	local minimumLoc = ""
	if doc.minimum ~= nil then
		minimumLoc = ctx.kwLocation("minimum")
		if not value.isFiniteNumber(doc.minimum) then
			context.schemaError(minimumLoc, "minimum must be a finite number")
		end
		minimum = doc.minimum :: number
	end

	local maximum: number? = nil
	local maximumLoc = ""
	if doc.maximum ~= nil then
		maximumLoc = ctx.kwLocation("maximum")
		if not value.isFiniteNumber(doc.maximum) then
			context.schemaError(maximumLoc, "maximum must be a finite number")
		end
		maximum = doc.maximum :: number
	end

	local exclusiveMinimum: number? = nil
	local exclusiveMinimumLoc = ""
	if doc.exclusiveMinimum ~= nil then
		exclusiveMinimumLoc = ctx.kwLocation("exclusiveMinimum")
		if not value.isFiniteNumber(doc.exclusiveMinimum) then
			context.schemaError(exclusiveMinimumLoc, "exclusiveMinimum must be a finite number")
		end
		exclusiveMinimum = doc.exclusiveMinimum :: number
	end

	local exclusiveMaximum: number? = nil
	local exclusiveMaximumLoc = ""
	if doc.exclusiveMaximum ~= nil then
		exclusiveMaximumLoc = ctx.kwLocation("exclusiveMaximum")
		if not value.isFiniteNumber(doc.exclusiveMaximum) then
			context.schemaError(exclusiveMaximumLoc, "exclusiveMaximum must be a finite number")
		end
		exclusiveMaximum = doc.exclusiveMaximum :: number
	end

	local multipleOf: number? = nil
	local multipleOfLoc = ""
	if doc.multipleOf ~= nil then
		multipleOfLoc = ctx.kwLocation("multipleOf")
		if not value.isFiniteNumber(doc.multipleOf) or (doc.multipleOf :: number) <= 0 then
			context.schemaError(multipleOfLoc, "multipleOf must be a finite number greater than 0")
		end
		multipleOf = doc.multipleOf :: number
	end

	if
		minimum == nil
		and maximum == nil
		and exclusiveMinimum == nil
		and exclusiveMaximum == nil
		and multipleOf == nil
	then
		return nil
	end

	return function(
		input: unknown,
		path: { PathSegment },
		_activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		if not value.isFiniteNumber(input) then
			return
		end

		local num = input :: number

		if minimum ~= nil and num < minimum then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_small",
					"minimum",
					minimumLoc,
					"must be at least " .. tostring(minimum)
				)
			)
		end

		if maximum ~= nil and num > maximum then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_big",
					"maximum",
					maximumLoc,
					"must be at most " .. tostring(maximum)
				)
			)
		end

		if exclusiveMinimum ~= nil and num <= exclusiveMinimum then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_small",
					"exclusiveMinimum",
					exclusiveMinimumLoc,
					"must be greater than " .. tostring(exclusiveMinimum)
				)
			)
		end

		if exclusiveMaximum ~= nil and num >= exclusiveMaximum then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"too_big",
					"exclusiveMaximum",
					exclusiveMaximumLoc,
					"must be less than " .. tostring(exclusiveMaximum)
				)
			)
		end

		if multipleOf ~= nil and not isMultipleOf(num, multipleOf) then
			table.insert(
				issues,
				issue.makeIssue(
					path,
					"not_multiple_of",
					"multipleOf",
					multipleOfLoc,
					"must be a multiple of " .. tostring(multipleOf)
				)
			)
		end
	end
end

local family: KeywordFamily = {
	keywords = { "minimum", "maximum", "exclusiveMinimum", "exclusiveMaximum", "multipleOf" },
	compile = compileNumbers,
}

return family
