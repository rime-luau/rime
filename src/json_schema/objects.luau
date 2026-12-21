--!strict

local context = require("./context")
local issue = require("../issue")
local pointer = require("./pointer")
local regexMatcher = require("../regex_matcher")
local types = require("../types")
local value = require("./value")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledNode = context.CompiledNode
type CompiledRegex = regexMatcher.CompiledRegex
type Issue = types.Issue
type IssueCode = types.IssueCode
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment

type PatternPropertyEntry = {
	compiled: CompiledRegex,
	node: CompiledNode,
}

local function compileRequired(raw: unknown, ctx: CompileContext): ({ string }?, string)
	if raw == nil then
		return nil, ""
	end
	local requiredLoc = ctx.kwLocation("required")
	local reqCount = value.inspectArray(raw)
	if reqCount == nil then
		error(
			"Schema error at " .. requiredLoc .. ": required must be an array of unique strings",
			0
		)
	end
	local reqArr = raw :: { [number]: unknown }
	local reqSegs = ctx.kwSegments("required")
	local list: { string } = {}
	local seenReq: { [string]: boolean } = {}
	for idx = 1, reqCount do
		local entry = reqArr[idx]
		local entryLoc = pointer.formatLocation(
			ctx.resource.baseUri,
			ctx.resource.isRoot,
			pointer.appendSegment(reqSegs, tostring(idx - 1))
		)
		if type(entry) ~= "string" then
			error("Schema error at " .. entryLoc .. ": required entries must be strings", 0)
		end
		if seenReq[entry] then
			context.schemaError(entryLoc, 'duplicate required property "' .. entry .. '"')
		end
		seenReq[entry] = true
		list[idx] = entry
	end
	return list, requiredLoc
end

local function pushIssue(
	issues: { Issue },
	path: { PathSegment },
	code: IssueCode,
	keyword: string,
	loc: string,
	rule: string
): ()
	table.insert(issues, issue.makeIssue(path, code, keyword, loc, rule))
end

local function checkChild(
	node: CompiledNode,
	childValue: unknown,
	path: { PathSegment },
	key: string,
	activeDepth: ActiveDepth,
	issues: { Issue }
): ()
	context.appendIssues(
		issues,
		context.runNode(node, childValue, context.appendPath(path, key), activeDepth)
	)
end

local function compileObjects(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	local minProperties, minPropertiesLoc =
		context.compileNonNegativeInt(doc.minProperties, "minProperties", ctx)
	local maxProperties, maxPropertiesLoc =
		context.compileNonNegativeInt(doc.maxProperties, "maxProperties", ctx)
	local requiredList, requiredLoc = compileRequired(doc.required, ctx)

	local propertiesMap: { [string]: CompiledNode }? = nil
	local propertyKeys: { string }? = nil
	if doc.properties ~= nil then
		if not value.isPlainObject(doc.properties) then
			context.schemaError(
				ctx.kwLocation("properties"),
				"properties must be an object mapping names to schemas"
			)
		end
		local propsTbl = doc.properties :: { [string]: unknown }
		local propSegs = ctx.kwSegments("properties")
		local sortedPropKeys = context.sortedKeys(propsTbl)
		local compiledProps: { [string]: CompiledNode } = {}
		for _, propName in ipairs(sortedPropKeys) do
			compiledProps[propName] = ctx.compileSchema(
				propsTbl[propName],
				ctx.resource,
				pointer.appendSegment(propSegs, propName),
				ctx.state
			)
		end
		propertiesMap = compiledProps
		propertyKeys = sortedPropKeys
	end

	local patternPropertiesList: { PatternPropertyEntry }? = nil
	if doc.patternProperties ~= nil then
		if not value.isPlainObject(doc.patternProperties) then
			context.schemaError(
				ctx.kwLocation("patternProperties"),
				"patternProperties must be an object mapping patterns to schemas"
			)
		end
		local ppTbl = doc.patternProperties :: { [string]: unknown }
		local ppSegs = ctx.kwSegments("patternProperties")
		local entries: { PatternPropertyEntry } = {}
		for _, pat in ipairs(context.sortedKeys(ppTbl)) do
			local entrySegs = pointer.appendSegment(ppSegs, pat)
			local entryLoc =
				pointer.formatLocation(ctx.resource.baseUri, ctx.resource.isRoot, entrySegs)
			local ok, compiled = pcall(regexMatcher.compile, pat)
			if not ok then
				context.schemaError(entryLoc, tostring(compiled))
			end
			table.insert(entries, {
				compiled = compiled :: CompiledRegex,
				node = ctx.compileSchema(ppTbl[pat], ctx.resource, entrySegs, ctx.state),
			})
		end
		patternPropertiesList = entries
	end

	local additionalBool, additionalNode, additionalLoc =
		context.compileBoolOrSchema(doc.additionalProperties, "additionalProperties", ctx)
	local propertyNamesBool, propertyNamesNode, propertyNamesLoc =
		context.compileBoolOrSchema(doc.propertyNames, "propertyNames", ctx)

	local hasChecks = minProperties ~= nil
		or maxProperties ~= nil
		or requiredList ~= nil
		or propertiesMap ~= nil
		or patternPropertiesList ~= nil
		or additionalBool == false
		or additionalNode ~= nil
		or propertyNamesBool == false
		or propertyNamesNode ~= nil

	if not hasChecks then
		return nil
	end

	return function(
		input: unknown,
		path: { PathSegment },
		activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		if not value.isPlainObject(input) then
			return
		end

		local tbl = input :: { [string]: unknown }
		local objKeys = context.sortedKeys(tbl)
		local propCount = #objKeys

		if minProperties ~= nil and propCount < minProperties then
			local rule = "must have at least "
				.. context.formatCount(minProperties, "property", "properties")
			pushIssue(issues, path, "too_small", "minProperties", minPropertiesLoc, rule)
		end

		if maxProperties ~= nil and propCount > maxProperties then
			local rule = "must have at most "
				.. context.formatCount(maxProperties, "property", "properties")
			pushIssue(issues, path, "too_big", "maxProperties", maxPropertiesLoc, rule)
		end

		if requiredList ~= nil then
			for _, reqKey in ipairs(requiredList) do
				if tbl[reqKey] == nil then
					local reqPath = context.appendPath(path, reqKey)
					pushIssue(
						issues,
						reqPath,
						"invalid_type",
						"required",
						requiredLoc,
						"is required"
					)
				end
			end
		end

		if propertiesMap ~= nil and propertyKeys ~= nil then
			for _, propKey in ipairs(propertyKeys) do
				local propVal = tbl[propKey]
				if propVal ~= nil then
					checkChild(propertiesMap[propKey], propVal, path, propKey, activeDepth, issues)
				end
			end
		end

		local matchedByPattern: { [string]: boolean } = {}
		if patternPropertiesList ~= nil then
			for _, objKey in ipairs(objKeys) do
				for _, entry in ipairs(patternPropertiesList) do
					if regexMatcher.test(entry.compiled, objKey) then
						matchedByPattern[objKey] = true
						checkChild(entry.node, tbl[objKey], path, objKey, activeDepth, issues)
					end
				end
			end
		end

		if additionalBool == false or additionalNode ~= nil then
			for _, objKey in ipairs(objKeys) do
				local inProperties = propertiesMap ~= nil and propertiesMap[objKey] ~= nil
				if not inProperties and not matchedByPattern[objKey] then
					if additionalBool == false then
						local keyPath = context.appendPath(path, objKey)
						pushIssue(
							issues,
							keyPath,
							"unrecognized_keys",
							"additionalProperties",
							additionalLoc,
							"is not allowed"
						)
					elseif additionalNode ~= nil then
						checkChild(additionalNode, tbl[objKey], path, objKey, activeDepth, issues)
					end
				end
			end
		end

		if propertyNamesBool == false or propertyNamesNode ~= nil then
			for _, objKey in ipairs(objKeys) do
				if propertyNamesBool == false then
					local keyPath = context.appendPath(path, objKey)
					pushIssue(
						issues,
						keyPath,
						"invalid_type",
						"propertyNames",
						propertyNamesLoc,
						"property name is not allowed"
					)
				elseif propertyNamesNode ~= nil then
					checkChild(propertyNamesNode, objKey, path, objKey, activeDepth, issues)
				end
			end
		end
	end
end

local family: KeywordFamily = {
	keywords = {
		"minProperties",
		"maxProperties",
		"required",
		"properties",
		"patternProperties",
		"additionalProperties",
		"propertyNames",
	},
	subschemas = {
		properties = "map",
		patternProperties = "map",
		additionalProperties = "single",
		propertyNames = "single",
	},
	compile = compileObjects,
}

return family
