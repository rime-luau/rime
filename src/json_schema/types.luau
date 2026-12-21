--!strict

local clone = require("../clone")
local context = require("./context")
local issue = require("../issue")
local pointer = require("./pointer")
local types = require("../types")
local value = require("./value")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type Issue = types.Issue
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

local VALID_JSON_TYPES: { [string]: boolean } = {
	null = true,
	boolean = true,
	object = true,
	array = true,
	number = true,
	string = true,
	integer = true,
}

local function matchesSingleType(input: unknown, expectedType: string): boolean
	if expectedType == "null" then
		return input == nil
	elseif expectedType == "boolean" then
		return type(input) == "boolean"
	elseif expectedType == "string" then
		return type(input) == "string"
	elseif expectedType == "number" then
		return value.isFiniteNumber(input)
	elseif expectedType == "integer" then
		return value.isFiniteNumber(input) and math.floor(input :: number) == input
	elseif expectedType == "object" then
		return value.isPlainObject(input)
	elseif expectedType == "array" then
		local count = value.inspectArray(input)
		return count ~= nil
	end
	return false
end

local function formatTypeRule(typeList: { string }, input: unknown): string
	if #typeList == 1 then
		local expected = typeList[1]
		if expected == "array" then
			local _, errRule = value.inspectArray(input)
			return errRule or "must be an array"
		elseif expected == "object" then
			return "must be an object"
		elseif expected == "integer" then
			return "must be an integer"
		elseif expected == "number" then
			if type(input) == "number" then
				return "must be a finite number"
			end
			return "must be a number"
		elseif expected == "string" then
			return "must be a string"
		elseif expected == "boolean" then
			return "must be a boolean"
		elseif expected == "null" then
			return "must be null"
		end
	end
	return "must be of type " .. table.concat(typeList, " or ")
end

local function compileTypes(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local typeList: { string }? = nil
	local typeLoc = ""
	if doc.type ~= nil then
		typeLoc = ctx.kwLocation("type")
		local rawType = doc.type
		if type(rawType) == "string" then
			if not VALID_JSON_TYPES[rawType] then
				context.schemaError(typeLoc, 'unknown JSON Schema type "' .. rawType .. '"')
			end
			typeList = { rawType }
		else
			local typeCount = value.inspectArray(rawType)
			if typeCount == nil or typeCount == 0 then
				error(
					"Schema error at "
						.. typeLoc
						.. ": type must be a JSON Schema type name or a non-empty array",
					0
				)
			end
			local list: { string } = {}
			local seenTypes: { [string]: boolean } = {}
			local typeSegs = ctx.kwSegments("type")
			local rawArr = rawType :: { [number]: unknown }
			for idx = 1, typeCount do
				local entry = rawArr[idx]
				local entryLoc = pointer.formatLocation(
					ctx.resource.baseUri,
					ctx.resource.isRoot,
					pointer.appendSegment(typeSegs, tostring(idx - 1))
				)
				if type(entry) ~= "string" then
					error("Schema error at " .. entryLoc .. ": type entry must be a string", 0)
				end
				if not VALID_JSON_TYPES[entry] then
					context.schemaError(entryLoc, 'unknown JSON Schema type "' .. entry .. '"')
				end
				if seenTypes[entry] then
					context.schemaError(entryLoc, 'duplicate type "' .. entry .. '"')
				end
				seenTypes[entry] = true
				list[idx] = entry
			end
			typeList = list
		end
	end

	local hasConst = doc.const ~= nil
	local constValue: unknown = nil
	local constLabel = ""
	local constLoc = ""
	if hasConst then
		constLoc = ctx.kwLocation("const")
		if not value.isJsonValue(doc.const) then
			context.schemaError(constLoc, "const must be a valid JSON value")
		end
		constValue = clone.cloneValue(doc.const)
		constLabel = value.formatValue(constValue)
	end

	local enumValues: { unknown }? = nil
	local enumLabel = ""
	local enumLoc = ""
	if doc.enum ~= nil then
		enumLoc = ctx.kwLocation("enum")
		local enumCount = value.inspectArray(doc.enum)
		if enumCount == nil then
			error("Schema error at " .. enumLoc .. ": enum must be an array", 0)
		end
		local copiedEnum: { unknown } = {}
		local formatted: { string } = {}
		local rawEnum = doc.enum :: { [number]: unknown }
		local enumSegs = ctx.kwSegments("enum")
		for idx = 1, enumCount do
			local entry = rawEnum[idx]
			if not value.isJsonValue(entry) then
				local entryLoc = pointer.formatLocation(
					ctx.resource.baseUri,
					ctx.resource.isRoot,
					pointer.appendSegment(enumSegs, tostring(idx - 1))
				)
				context.schemaError(entryLoc, "enum entry must be a valid JSON value")
			end
			copiedEnum[idx] = clone.cloneValue(entry)
			formatted[idx] = value.formatValue(copiedEnum[idx])
		end
		enumValues = copiedEnum
		enumLabel = table.concat(formatted, ", ")
	end

	if typeList == nil and not hasConst and enumValues == nil then
		return nil
	end

	return function(
		input: unknown,
		path: { PathSegment },
		_activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		if typeList ~= nil then
			local matchedType = false
			for _, expectedType in ipairs(typeList) do
				if matchesSingleType(input, expectedType) then
					matchedType = true
					break
				end
			end
			if not matchedType then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_type",
						"type",
						typeLoc,
						formatTypeRule(typeList, input)
					)
				)
			end
		end

		if hasConst then
			if not value.jsonEqual(input, constValue) then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_literal",
						"const",
						constLoc,
						"must equal " .. constLabel
					)
				)
			end
		end

		if enumValues ~= nil then
			local matchedEnum = false
			for _, candidate in ipairs(enumValues) do
				if value.jsonEqual(input, candidate) then
					matchedEnum = true
					break
				end
			end
			if not matchedEnum then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_enum_value",
						"enum",
						enumLoc,
						if #enumValues == 0
							then "cannot match empty enum"
							else "must be one of " .. enumLabel
					)
				)
			end
		end
	end
end

local family: KeywordFamily = {
	keywords = { "type", "const", "enum" },
	compile = compileTypes,
}

return family
