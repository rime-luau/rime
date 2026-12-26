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

type DiscriminatorEntry = {
	option: AnySchema,
	isNull: boolean,
	value: unknown,
}

local function describeOption(idx: number): string
	return "discriminatedUnion option " .. tostring(idx)
end

local function formatEntry(entry: DiscriminatorEntry): string
	if entry.isNull then
		return "null"
	end
	if type(entry.value) == "string" then
		return string.format("%q", entry.value :: string)
	end
	return tostring(entry.value)
end

local function createDiscriminatedUnion<Options>(
	key: string,
	options: Options
): Schema<infer.InferUnion<Options>>
	if type(key) ~= "string" or #key == 0 then
		error("discriminatedUnion expects a non-empty string key", 2)
	end

	if type(options) ~= "table" then
		error("discriminatedUnion expects a non-empty list of options", 2)
	end

	local count = 0
	local maxIndex = 0
	for optKey in pairs(options :: { [any]: any }) do
		if
			type(optKey) ~= "number"
			or optKey < 1
			or math.floor(optKey) ~= optKey
			or optKey == math.huge
		then
			error("discriminatedUnion expects a contiguous list of options", 2)
		end
		count += 1
		if optKey > maxIndex then
			maxIndex = optKey
		end
	end
	if count == 0 or count < maxIndex then
		error("discriminatedUnion expects a non-empty contiguous list of options", 2)
	end

	local rawOptions = options :: { [number]: any }
	local entries: { DiscriminatorEntry } = {}
	local oneOf: { JsonSchema } = {}
	local usedValues: { [string]: number } = {}
	local nullUsedBy: number? = nil

	for idx = 1, count do
		local option = rawOptions[idx]
		if not schemaBase.isSchema(option) then
			error(describeOption(idx) .. " must be a schema", 2)
		end
		local optSchema = option :: AnySchema
		local optDef = optSchema.definition
		if optDef.type ~= "object" or type(optDef.properties) ~= "table" then
			error(describeOption(idx) .. " must be an object schema", 2)
		end
		local propDef = (optDef.properties :: { [string]: any })[key]
		if type(propDef) ~= "table" then
			error(describeOption(idx) .. ' must have a literal at "' .. key .. '"', 2)
		end

		local isNull = false
		local literalValue: unknown = nil
		if propDef.const ~= nil then
			literalValue = propDef.const
		elseif propDef.type == "null" then
			isNull = true
		else
			error(describeOption(idx) .. ' must have a literal at "' .. key .. '"', 2)
		end

		if isNull then
			if nullUsedBy ~= nil then
				error(
					describeOption(idx)
						.. " duplicates the discriminator used by option "
						.. tostring(nullUsedBy),
					2
				)
			end
			nullUsedBy = idx
		else
			local formatted = type(literalValue) .. ":" .. tostring(literalValue)
			local prior = usedValues[formatted]
			if prior ~= nil then
				error(
					describeOption(idx)
						.. " duplicates the discriminator used by option "
						.. tostring(prior),
					2
				)
			end
			usedValues[formatted] = idx
		end

		entries[idx] = { option = optSchema, isNull = isNull, value = literalValue }
		oneOf[idx] = clone.cloneValue(optDef) :: JsonSchema
	end

	local allowedParts: { string } = {}
	for idx, entry in ipairs(entries) do
		allowedParts[idx] = formatEntry(entry)
	end
	local allowedText = table.concat(allowedParts, ", ")

	local oneOfSchemaPath = issue.makeSchemaPath({ "oneOf" })

	local function findMatch(value: unknown): AnySchema?
		local actual: unknown = nil
		if type(value) == "table" then
			actual = (value :: { [string]: unknown })[key]
		end
		for _, entry in ipairs(entries) do
			if entry.isNull then
				if actual == nil then
					return entry.option
				end
			elseif actual == entry.value and type(actual) == type(entry.value) then
				return entry.option
			end
		end
		return nil
	end

	local function missingIssue(): Issue
		return issue.makeIssue(
			{ key },
			"invalid_union",
			"oneOf",
			oneOfSchemaPath,
			'must have "' .. key .. '" equal to one of ' .. allowedText
		)
	end

	local function check(value: unknown): { Issue }
		local matched = findMatch(value)
		if matched == nil then
			return { missingIssue() }
		end
		return matched:check(value)
	end

	local function safeParse(value: unknown): SafeParseResult<any>
		local matched = findMatch(value)
		if matched == nil then
			return {
				success = false,
				issues = { missingIssue() },
			}
		end
		return matched:safeParse(value)
	end

	return schemaBase.makeFromSafeParse({ oneOf = oneOf }, check, safeParse)
end

return createDiscriminatedUnion
