--!strict

local clone = require("./clone")
local issue = require("./issue")
local jsonPointer = require("./json_pointer")
local jsonSchemaRegistry = require("./json_schema_registry")
local jsonValue = require("./json_value")
local regexMatcher = require("./regex_matcher")
local schemaBase = require("./schema")
local types = require("./types")

type CompiledRegex = regexMatcher.CompiledRegex
type FromJsonSchemaOptions = types.FromJsonSchemaOptions
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument
type PathSegment = types.PathSegment
type Schema<T> = types.Schema<T>
type SchemaRegistry = jsonSchemaRegistry.SchemaRegistry
type SchemaResource = jsonSchemaRegistry.SchemaResource

type ActiveDepth = { [CompiledNode]: number }

type CompiledNode = {
	location: string,
	validate: ((value: unknown, path: { PathSegment }, activeDepth: ActiveDepth) -> { Issue })?,
}

type CompilerState = {
	registry: SchemaRegistry,
	nodeCache: { [SchemaResource]: { [string]: CompiledNode } },
}

type PatternPropertyEntry = {
	pattern: string,
	compiled: CompiledRegex,
	node: CompiledNode,
}

local KNOWN_KEYWORDS: { [string]: boolean } = {
	-- Core and references
	["$schema"] = true,
	["$id"] = true,
	["$ref"] = true,
	["$defs"] = true,
	-- Annotations
	title = true,
	description = true,
	default = true,
	examples = true,
	deprecated = true,
	readOnly = true,
	writeOnly = true,
	["$comment"] = true,
	-- Value type and constants
	type = true,
	enum = true,
	const = true,
	-- String
	minLength = true,
	maxLength = true,
	pattern = true,
	-- Number
	minimum = true,
	maximum = true,
	exclusiveMinimum = true,
	exclusiveMaximum = true,
	multipleOf = true,
	-- Object
	properties = true,
	required = true,
	additionalProperties = true,
	patternProperties = true,
	propertyNames = true,
	minProperties = true,
	maxProperties = true,
	-- Array
	items = true,
	prefixItems = true,
	minItems = true,
	maxItems = true,
	uniqueItems = true,
	contains = true,
	-- Combinators and conditionals
	allOf = true,
	anyOf = true,
	oneOf = true,
	["not"] = true,
	["if"] = true,
	["then"] = true,
	["else"] = true,
}

local VALID_JSON_TYPES: { [string]: boolean } = {
	null = true,
	boolean = true,
	object = true,
	array = true,
	number = true,
	string = true,
	integer = true,
}

local function schemaError(location: string, detail: string): never
	error("Schema error at " .. location .. ": " .. detail, 0)
end

local function sortedKeys(tbl: { [string]: any }): { string }
	local keys: { string } = {}
	for key in pairs(tbl) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function appendPath(path: { PathSegment }, segment: PathSegment): { PathSegment }
	local nextPath: { PathSegment } = {}
	for idx, existing in ipairs(path) do
		nextPath[idx] = existing
	end
	table.insert(nextPath, segment)
	return nextPath
end

local function appendIssues(target: { Issue }, items: { Issue }): ()
	for _, item in ipairs(items) do
		table.insert(target, item)
	end
end

local function formatCount(count: number, singular: string, plural: string): string
	if count == 1 then
		return "1 " .. singular
	end
	return tostring(count) .. " " .. plural
end

local function matchesSingleType(value: unknown, expectedType: string): boolean
	if expectedType == "null" then
		return value == nil
	elseif expectedType == "boolean" then
		return type(value) == "boolean"
	elseif expectedType == "string" then
		return type(value) == "string"
	elseif expectedType == "number" then
		return jsonValue.isFiniteNumber(value)
	elseif expectedType == "integer" then
		return jsonValue.isFiniteNumber(value) and math.floor(value :: number) == value
	elseif expectedType == "object" then
		return jsonValue.isPlainObject(value)
	elseif expectedType == "array" then
		local count = jsonValue.inspectArray(value)
		return count ~= nil
	end
	return false
end

local function formatTypeRule(typeList: { string }, value: unknown): string
	if #typeList == 1 then
		local expected = typeList[1]
		if expected == "array" then
			local _, errRule = jsonValue.inspectArray(value)
			return errRule or "must be an array"
		elseif expected == "object" then
			return "must be an object"
		elseif expected == "integer" then
			return "must be an integer"
		elseif expected == "number" then
			if type(value) == "number" then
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

local function runNode(
	node: CompiledNode,
	value: unknown,
	path: { PathSegment },
	activeDepth: ActiveDepth
): { Issue }
	local validator = node.validate
	if validator == nil then
		return {}
	end
	return validator(value, path, activeDepth)
end

local function getOrCreateResourceCache(
	state: CompilerState,
	resource: SchemaResource
): { [string]: CompiledNode }
	local cache = state.nodeCache[resource]
	if cache == nil then
		cache = {}
		state.nodeCache[resource] = cache
	end
	return cache
end

local function compileSubschemaArray(
	rawList: unknown,
	keyword: string,
	resource: SchemaResource,
	kwSegments: { string },
	kwLocation: string,
	state: CompilerState,
	compileFn: (
		rawSchema: unknown,
		resource: SchemaResource,
		segments: { string },
		state: CompilerState
	) -> CompiledNode
): { CompiledNode }
	local count = jsonValue.inspectArray(rawList)
	if count == nil or count == 0 then
		error(
			"Schema error at "
				.. kwLocation
				.. ": "
				.. keyword
				.. " must be a non-empty array of schemas",
			0
		)
	end

	local arr = rawList :: { [number]: unknown }
	local nodes: { CompiledNode } = {}
	for idx = 1, count do
		local itemSegments = jsonPointer.appendSegment(kwSegments, tostring(idx - 1))
		nodes[idx] = compileFn(arr[idx], resource, itemSegments, state)
	end
	return nodes
end

local function validateAlwaysTrue(
	_value: unknown,
	_path: { PathSegment },
	_activeDepth: ActiveDepth
): { Issue }
	return {}
end

local function compileSchema(
	rawSchema: unknown,
	resource: SchemaResource,
	segments: { string },
	state: CompilerState
): CompiledNode
	local activeResource = resource
	local activeSegments = segments

	if type(rawSchema) == "table" then
		local embedded = state.registry.byTable[rawSchema :: { [any]: any }]
		if embedded ~= nil and embedded ~= resource then
			activeResource = embedded
			activeSegments = {}
		end
	end

	local pointerKey = issue.makeSchemaPath(activeSegments)
	local resourceCache = getOrCreateResourceCache(state, activeResource)
	local cached = resourceCache[pointerKey]
	if cached ~= nil then
		return cached
	end

	local nodeLocation =
		jsonPointer.formatLocation(activeResource.baseUri, activeResource.isRoot, activeSegments)

	if type(rawSchema) == "boolean" then
		local boolNode: CompiledNode = {
			location = nodeLocation,
			validate = if rawSchema
				then validateAlwaysTrue
				else function(
					_value: unknown,
					path: { PathSegment },
					_activeDepth: ActiveDepth
				): { Issue }
					return {
						issue.makeIssue(
							path,
							"invalid_type",
							"false",
							nodeLocation,
							"is disallowed by false schema"
						),
					}
				end,
		}
		resourceCache[pointerKey] = boolNode
		return boolNode
	end

	if not jsonValue.isPlainObject(rawSchema) then
		schemaError(nodeLocation, "schema must be a boolean or an object")
	end

	local node: CompiledNode = {
		location = nodeLocation,
		validate = nil,
	}
	-- Register placeholder before compiling children or resolving $ref to break recursive cycles.
	resourceCache[pointerKey] = node

	local doc = rawSchema :: JsonSchema
	local keys = sortedKeys(doc)

	local function kwSegments(keyword: string): { string }
		return jsonPointer.appendSegment(activeSegments, keyword)
	end

	local function kwLocation(keyword: string): string
		return jsonPointer.formatLocation(
			activeResource.baseUri,
			activeResource.isRoot,
			kwSegments(keyword)
		)
	end

	for _, key in ipairs(keys) do
		if not KNOWN_KEYWORDS[key] then
			schemaError(kwLocation(key), 'unknown keyword "' .. key .. '"')
		end
	end

	if doc["$schema"] ~= nil and type(doc["$schema"]) ~= "string" then
		schemaError(kwLocation("$schema"), '"$schema" must be a string')
	end
	if doc["$id"] ~= nil then
		local rawId = doc["$id"]
		if type(rawId) ~= "string" or #rawId == 0 or string.find(rawId, "#", 1, true) ~= nil then
			schemaError(kwLocation("$id"), '"$id" must be a non-empty string without "#"')
		end
	end
	if doc["$comment"] ~= nil and type(doc["$comment"]) ~= "string" then
		schemaError(kwLocation("$comment"), '"$comment" must be a string')
	end
	if doc.title ~= nil and type(doc.title) ~= "string" then
		schemaError(kwLocation("title"), "title must be a string")
	end
	if doc.description ~= nil and type(doc.description) ~= "string" then
		schemaError(kwLocation("description"), "description must be a string")
	end
	if doc.default ~= nil and not jsonValue.isJsonValue(doc.default) then
		schemaError(kwLocation("default"), "default must be a valid JSON value")
	end
	if doc.examples ~= nil then
		local exCount = jsonValue.inspectArray(doc.examples)
		if exCount == nil then
			error("Schema error at " .. kwLocation("examples") .. ": examples must be an array", 0)
		end
		local exArr = doc.examples :: { [number]: unknown }
		local exSegs = kwSegments("examples")
		for idx = 1, exCount do
			if not jsonValue.isJsonValue(exArr[idx]) then
				local entryLoc = jsonPointer.formatLocation(
					activeResource.baseUri,
					activeResource.isRoot,
					jsonPointer.appendSegment(exSegs, tostring(idx - 1))
				)
				schemaError(entryLoc, "example entry must be a valid JSON value")
			end
		end
	end
	if doc.deprecated ~= nil and type(doc.deprecated) ~= "boolean" then
		schemaError(kwLocation("deprecated"), "deprecated must be a boolean")
	end
	if doc.readOnly ~= nil and type(doc.readOnly) ~= "boolean" then
		schemaError(kwLocation("readOnly"), "readOnly must be a boolean")
	end
	if doc.writeOnly ~= nil and type(doc.writeOnly) ~= "boolean" then
		schemaError(kwLocation("writeOnly"), "writeOnly must be a boolean")
	end

	if doc["$defs"] ~= nil then
		local defsLoc = kwLocation("$defs")
		if not jsonValue.isPlainObject(doc["$defs"]) then
			schemaError(defsLoc, '"$defs" must be an object mapping names to schemas')
		end
		local defsTbl = doc["$defs"] :: { [string]: unknown }
		local defsSegs = kwSegments("$defs")
		for _, defName in ipairs(sortedKeys(defsTbl)) do
			compileSchema(
				defsTbl[defName],
				activeResource,
				jsonPointer.appendSegment(defsSegs, defName),
				state
			)
		end
	end

	local refNode: CompiledNode? = nil
	if doc["$ref"] ~= nil then
		local refLoc = kwLocation("$ref")
		if type(doc["$ref"]) ~= "string" then
			schemaError(refLoc, '"$ref" must be a string')
		end
		local targetResource, targetRaw, targetSegments =
			jsonSchemaRegistry.resolveReference(state.registry, activeResource, doc["$ref"], refLoc)
		refNode = compileSchema(targetRaw, targetResource, targetSegments, state)
	end

	local typeList: { string }? = nil
	local typeLoc: string = ""
	if doc.type ~= nil then
		typeLoc = kwLocation("type")
		local rawType = doc.type
		if type(rawType) == "string" then
			if not VALID_JSON_TYPES[rawType] then
				schemaError(typeLoc, 'unknown JSON Schema type "' .. rawType .. '"')
			end
			typeList = { rawType }
		else
			local typeCount = jsonValue.inspectArray(rawType)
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
			local typeSegs = kwSegments("type")
			local rawArr = rawType :: { [number]: unknown }
			for idx = 1, typeCount do
				local entry = rawArr[idx]
				local entryLoc = jsonPointer.formatLocation(
					activeResource.baseUri,
					activeResource.isRoot,
					jsonPointer.appendSegment(typeSegs, tostring(idx - 1))
				)
				if type(entry) ~= "string" then
					error("Schema error at " .. entryLoc .. ": type entry must be a string", 0)
				end
				if not VALID_JSON_TYPES[entry] then
					schemaError(entryLoc, 'unknown JSON Schema type "' .. entry .. '"')
				end
				if seenTypes[entry] then
					schemaError(entryLoc, 'duplicate type "' .. entry .. '"')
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
		constLoc = kwLocation("const")
		if not jsonValue.isJsonValue(doc.const) then
			schemaError(constLoc, "const must be a valid JSON value")
		end
		constValue = clone.cloneValue(doc.const)
		constLabel = jsonValue.formatValue(constValue)
	end

	local enumValues: { unknown }? = nil
	local enumLabel = ""
	local enumLoc = ""
	if doc.enum ~= nil then
		enumLoc = kwLocation("enum")
		local enumCount = jsonValue.inspectArray(doc.enum)
		if enumCount == nil then
			error("Schema error at " .. enumLoc .. ": enum must be an array", 0)
		end
		local copiedEnum: { unknown } = {}
		local formatted: { string } = {}
		local rawEnum = doc.enum :: { [number]: unknown }
		local enumSegs = kwSegments("enum")
		for idx = 1, enumCount do
			local entry = rawEnum[idx]
			if not jsonValue.isJsonValue(entry) then
				local entryLoc = jsonPointer.formatLocation(
					activeResource.baseUri,
					activeResource.isRoot,
					jsonPointer.appendSegment(enumSegs, tostring(idx - 1))
				)
				schemaError(entryLoc, "enum entry must be a valid JSON value")
			end
			copiedEnum[idx] = clone.cloneValue(entry)
			formatted[idx] = jsonValue.formatValue(copiedEnum[idx])
		end
		enumValues = copiedEnum
		enumLabel = table.concat(formatted, ", ")
	end

	local minLength: number? = nil
	local minLengthLoc = ""
	if doc.minLength ~= nil then
		minLengthLoc = kwLocation("minLength")
		if not jsonValue.isNonNegativeInteger(doc.minLength) then
			schemaError(minLengthLoc, "minLength must be a non-negative integer")
		end
		minLength = doc.minLength :: number
	end

	local maxLength: number? = nil
	local maxLengthLoc = ""
	if doc.maxLength ~= nil then
		maxLengthLoc = kwLocation("maxLength")
		if not jsonValue.isNonNegativeInteger(doc.maxLength) then
			schemaError(maxLengthLoc, "maxLength must be a non-negative integer")
		end
		maxLength = doc.maxLength :: number
	end

	local compiledPattern: CompiledRegex? = nil
	local patternLoc = ""
	if doc.pattern ~= nil then
		patternLoc = kwLocation("pattern")
		if type(doc.pattern) ~= "string" then
			schemaError(patternLoc, "pattern must be a string")
		end
		local ok, result = pcall(regexMatcher.compile, doc.pattern)
		if not ok then
			schemaError(patternLoc, tostring(result))
		end
		compiledPattern = result :: CompiledRegex
	end

	local minimum: number? = nil
	local minimumLoc = ""
	if doc.minimum ~= nil then
		minimumLoc = kwLocation("minimum")
		if not jsonValue.isFiniteNumber(doc.minimum) then
			schemaError(minimumLoc, "minimum must be a finite number")
		end
		minimum = doc.minimum :: number
	end

	local maximum: number? = nil
	local maximumLoc = ""
	if doc.maximum ~= nil then
		maximumLoc = kwLocation("maximum")
		if not jsonValue.isFiniteNumber(doc.maximum) then
			schemaError(maximumLoc, "maximum must be a finite number")
		end
		maximum = doc.maximum :: number
	end

	local exclusiveMinimum: number? = nil
	local exclusiveMinimumLoc = ""
	if doc.exclusiveMinimum ~= nil then
		exclusiveMinimumLoc = kwLocation("exclusiveMinimum")
		if not jsonValue.isFiniteNumber(doc.exclusiveMinimum) then
			schemaError(exclusiveMinimumLoc, "exclusiveMinimum must be a finite number")
		end
		exclusiveMinimum = doc.exclusiveMinimum :: number
	end

	local exclusiveMaximum: number? = nil
	local exclusiveMaximumLoc = ""
	if doc.exclusiveMaximum ~= nil then
		exclusiveMaximumLoc = kwLocation("exclusiveMaximum")
		if not jsonValue.isFiniteNumber(doc.exclusiveMaximum) then
			schemaError(exclusiveMaximumLoc, "exclusiveMaximum must be a finite number")
		end
		exclusiveMaximum = doc.exclusiveMaximum :: number
	end

	local multipleOf: number? = nil
	local multipleOfLoc = ""
	if doc.multipleOf ~= nil then
		multipleOfLoc = kwLocation("multipleOf")
		if not jsonValue.isFiniteNumber(doc.multipleOf) or (doc.multipleOf :: number) <= 0 then
			schemaError(multipleOfLoc, "multipleOf must be a finite number greater than 0")
		end
		multipleOf = doc.multipleOf :: number
	end

	local minProperties: number? = nil
	local minPropertiesLoc = ""
	if doc.minProperties ~= nil then
		minPropertiesLoc = kwLocation("minProperties")
		if not jsonValue.isNonNegativeInteger(doc.minProperties) then
			schemaError(minPropertiesLoc, "minProperties must be a non-negative integer")
		end
		minProperties = doc.minProperties :: number
	end

	local maxProperties: number? = nil
	local maxPropertiesLoc = ""
	if doc.maxProperties ~= nil then
		maxPropertiesLoc = kwLocation("maxProperties")
		if not jsonValue.isNonNegativeInteger(doc.maxProperties) then
			schemaError(maxPropertiesLoc, "maxProperties must be a non-negative integer")
		end
		maxProperties = doc.maxProperties :: number
	end

	local requiredList: { string }? = nil
	local requiredLoc = ""
	if doc.required ~= nil then
		requiredLoc = kwLocation("required")
		local reqCount = jsonValue.inspectArray(doc.required)
		if reqCount == nil then
			error(
				"Schema error at " .. requiredLoc .. ": required must be an array of unique strings",
				0
			)
		end
		local reqArr = doc.required :: { [number]: unknown }
		local reqSegs = kwSegments("required")
		local list: { string } = {}
		local seenReq: { [string]: boolean } = {}
		for idx = 1, reqCount do
			local entry = reqArr[idx]
			local entryLoc = jsonPointer.formatLocation(
				activeResource.baseUri,
				activeResource.isRoot,
				jsonPointer.appendSegment(reqSegs, tostring(idx - 1))
			)
			if type(entry) ~= "string" then
				error("Schema error at " .. entryLoc .. ": required entries must be strings", 0)
			end
			if seenReq[entry] then
				schemaError(entryLoc, 'duplicate required property "' .. entry .. '"')
			end
			seenReq[entry] = true
			list[idx] = entry
		end
		requiredList = list
	end

	local propertiesMap: { [string]: CompiledNode }? = nil
	local propertyKeys: { string }? = nil
	if doc.properties ~= nil then
		local propsLoc = kwLocation("properties")
		if not jsonValue.isPlainObject(doc.properties) then
			schemaError(propsLoc, "properties must be an object mapping names to schemas")
		end
		local propsTbl = doc.properties :: { [string]: unknown }
		local propSegs = kwSegments("properties")
		local sortedPropKeys = sortedKeys(propsTbl)
		local compiledProps: { [string]: CompiledNode } = {}
		for _, propName in ipairs(sortedPropKeys) do
			compiledProps[propName] = compileSchema(
				propsTbl[propName],
				activeResource,
				jsonPointer.appendSegment(propSegs, propName),
				state
			)
		end
		propertiesMap = compiledProps
		propertyKeys = sortedPropKeys
	end

	local patternPropertiesList: { PatternPropertyEntry }? = nil
	if doc.patternProperties ~= nil then
		local ppLoc = kwLocation("patternProperties")
		if not jsonValue.isPlainObject(doc.patternProperties) then
			schemaError(ppLoc, "patternProperties must be an object mapping patterns to schemas")
		end
		local ppTbl = doc.patternProperties :: { [string]: unknown }
		local ppSegs = kwSegments("patternProperties")
		local entries: { PatternPropertyEntry } = {}
		for _, pat in ipairs(sortedKeys(ppTbl)) do
			local entrySegs = jsonPointer.appendSegment(ppSegs, pat)
			local entryLoc =
				jsonPointer.formatLocation(activeResource.baseUri, activeResource.isRoot, entrySegs)
			local ok, compiled = pcall(regexMatcher.compile, pat)
			if not ok then
				schemaError(entryLoc, tostring(compiled))
			end
			local subNode = compileSchema(ppTbl[pat], activeResource, entrySegs, state)
			table.insert(entries, {
				pattern = pat,
				compiled = compiled :: CompiledRegex,
				node = subNode,
			})
		end
		patternPropertiesList = entries
	end

	local additionalBool: boolean? = nil
	local additionalNode: CompiledNode? = nil
	local additionalLoc = ""
	if doc.additionalProperties ~= nil then
		additionalLoc = kwLocation("additionalProperties")
		local rawAdditional = doc.additionalProperties
		if type(rawAdditional) == "boolean" then
			additionalBool = rawAdditional
		elseif jsonValue.isPlainObject(rawAdditional) then
			additionalNode = compileSchema(
				rawAdditional,
				activeResource,
				kwSegments("additionalProperties"),
				state
			)
		else
			schemaError(additionalLoc, "additionalProperties must be a boolean or an object")
		end
	end

	local propertyNamesBool: boolean? = nil
	local propertyNamesNode: CompiledNode? = nil
	local propertyNamesLoc = ""
	if doc.propertyNames ~= nil then
		propertyNamesLoc = kwLocation("propertyNames")
		local rawPropNames = doc.propertyNames
		if type(rawPropNames) == "boolean" then
			propertyNamesBool = rawPropNames
		elseif jsonValue.isPlainObject(rawPropNames) then
			propertyNamesNode =
				compileSchema(rawPropNames, activeResource, kwSegments("propertyNames"), state)
		else
			schemaError(propertyNamesLoc, "propertyNames must be a boolean or an object")
		end
	end

	local minItems: number? = nil
	local minItemsLoc = ""
	if doc.minItems ~= nil then
		minItemsLoc = kwLocation("minItems")
		if not jsonValue.isNonNegativeInteger(doc.minItems) then
			schemaError(minItemsLoc, "minItems must be a non-negative integer")
		end
		minItems = doc.minItems :: number
	end

	local maxItems: number? = nil
	local maxItemsLoc = ""
	if doc.maxItems ~= nil then
		maxItemsLoc = kwLocation("maxItems")
		if not jsonValue.isNonNegativeInteger(doc.maxItems) then
			schemaError(maxItemsLoc, "maxItems must be a non-negative integer")
		end
		maxItems = doc.maxItems :: number
	end

	local uniqueItems = false
	local uniqueItemsLoc = ""
	if doc.uniqueItems ~= nil then
		uniqueItemsLoc = kwLocation("uniqueItems")
		if type(doc.uniqueItems) ~= "boolean" then
			schemaError(uniqueItemsLoc, "uniqueItems must be a boolean")
		end
		uniqueItems = doc.uniqueItems :: boolean
	end

	local prefixNodes: { CompiledNode }? = nil
	if doc.prefixItems ~= nil then
		prefixNodes = compileSubschemaArray(
			doc.prefixItems,
			"prefixItems",
			activeResource,
			kwSegments("prefixItems"),
			kwLocation("prefixItems"),
			state,
			compileSchema
		)
	end

	local itemsBool: boolean? = nil
	local itemsNode: CompiledNode? = nil
	local itemsLoc = ""
	if doc.items ~= nil then
		itemsLoc = kwLocation("items")
		local rawItems = doc.items
		if type(rawItems) == "boolean" then
			itemsBool = rawItems
		elseif jsonValue.isPlainObject(rawItems) then
			itemsNode = compileSchema(rawItems, activeResource, kwSegments("items"), state)
		else
			schemaError(itemsLoc, "items must be a boolean or an object")
		end
	end

	local containsNode: CompiledNode? = nil
	local containsLoc = ""
	if doc.contains ~= nil then
		containsLoc = kwLocation("contains")
		containsNode = compileSchema(doc.contains, activeResource, kwSegments("contains"), state)
	end

	local allOfNodes: { CompiledNode }? = nil
	if doc.allOf ~= nil then
		allOfNodes = compileSubschemaArray(
			doc.allOf,
			"allOf",
			activeResource,
			kwSegments("allOf"),
			kwLocation("allOf"),
			state,
			compileSchema
		)
	end

	local anyOfNodes: { CompiledNode }? = nil
	local anyOfLoc = ""
	if doc.anyOf ~= nil then
		anyOfLoc = kwLocation("anyOf")
		anyOfNodes = compileSubschemaArray(
			doc.anyOf,
			"anyOf",
			activeResource,
			kwSegments("anyOf"),
			anyOfLoc,
			state,
			compileSchema
		)
	end

	local oneOfNodes: { CompiledNode }? = nil
	local oneOfLoc = ""
	if doc.oneOf ~= nil then
		oneOfLoc = kwLocation("oneOf")
		oneOfNodes = compileSubschemaArray(
			doc.oneOf,
			"oneOf",
			activeResource,
			kwSegments("oneOf"),
			oneOfLoc,
			state,
			compileSchema
		)
	end

	local notNode: CompiledNode? = nil
	local notLoc = ""
	if doc["not"] ~= nil then
		notLoc = kwLocation("not")
		notNode = compileSchema(doc["not"], activeResource, kwSegments("not"), state)
	end

	local ifNode: CompiledNode? = nil
	if doc["if"] ~= nil then
		ifNode = compileSchema(doc["if"], activeResource, kwSegments("if"), state)
	end

	local thenNode: CompiledNode? = nil
	if doc["then"] ~= nil then
		thenNode = compileSchema(doc["then"], activeResource, kwSegments("then"), state)
	end

	local elseNode: CompiledNode? = nil
	if doc["else"] ~= nil then
		elseNode = compileSchema(doc["else"], activeResource, kwSegments("else"), state)
	end

	local hasObjectChecks = minProperties ~= nil
		or maxProperties ~= nil
		or requiredList ~= nil
		or propertiesMap ~= nil
		or patternPropertiesList ~= nil
		or additionalBool == false
		or additionalNode ~= nil
		or propertyNamesBool == false
		or propertyNamesNode ~= nil

	local hasArrayChecks = minItems ~= nil
		or maxItems ~= nil
		or uniqueItems
		or prefixNodes ~= nil
		or itemsBool == false
		or itemsNode ~= nil
		or containsNode ~= nil

	node.validate = function(
		value: unknown,
		path: { PathSegment },
		activeDepth: ActiveDepth
	): { Issue }
		local depth = #path
		local prevDepth = activeDepth[node]
		if prevDepth == depth then
			return {}
		end
		activeDepth[node] = depth

		local issues: { Issue } = {}

		if refNode ~= nil then
			appendIssues(issues, runNode(refNode, value, path, activeDepth))
		end

		if typeList ~= nil then
			local matchedType = false
			for _, expectedType in ipairs(typeList) do
				if matchesSingleType(value, expectedType) then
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
						formatTypeRule(typeList, value)
					)
				)
			end
		end

		if hasConst then
			if not jsonValue.jsonEqual(value, constValue) then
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
				if jsonValue.jsonEqual(value, candidate) then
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

		if type(value) == "string" then
			local strVal = value :: string
			local charLength = utf8.len(strVal) or #strVal

			if minLength ~= nil and charLength < minLength then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"too_small",
						"minLength",
						minLengthLoc,
						"must be at least " .. formatCount(minLength, "character", "characters")
					)
				)
			end

			if maxLength ~= nil and charLength > maxLength then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"too_big",
						"maxLength",
						maxLengthLoc,
						"must be at most " .. formatCount(maxLength, "character", "characters")
					)
				)
			end

			if compiledPattern ~= nil and not regexMatcher.test(compiledPattern, strVal) then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_string",
						"pattern",
						patternLoc,
						"must match pattern /" .. compiledPattern.pattern .. "/"
					)
				)
			end
		end

		if jsonValue.isFiniteNumber(value) then
			local num = value :: number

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

			if multipleOf ~= nil and not jsonValue.isMultipleOf(num, multipleOf) then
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

		if hasObjectChecks and jsonValue.isPlainObject(value) then
			local tbl = value :: { [string]: unknown }
			local objKeys = sortedKeys(tbl)
			local propCount = #objKeys

			if minProperties ~= nil and propCount < minProperties then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"too_small",
						"minProperties",
						minPropertiesLoc,
						"must have at least "
							.. formatCount(minProperties, "property", "properties")
					)
				)
			end

			if maxProperties ~= nil and propCount > maxProperties then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"too_big",
						"maxProperties",
						maxPropertiesLoc,
						"must have at most " .. formatCount(maxProperties, "property", "properties")
					)
				)
			end

			if requiredList ~= nil then
				for _, reqKey in ipairs(requiredList) do
					if tbl[reqKey] == nil then
						table.insert(
							issues,
							issue.makeIssue(
								appendPath(path, reqKey),
								"invalid_type",
								"required",
								requiredLoc,
								"is required"
							)
						)
					end
				end
			end

			if propertiesMap ~= nil and propertyKeys ~= nil then
				for _, propKey in ipairs(propertyKeys) do
					local propVal = tbl[propKey]
					if propVal ~= nil then
						appendIssues(
							issues,
							runNode(
								propertiesMap[propKey],
								propVal,
								appendPath(path, propKey),
								activeDepth
							)
						)
					end
				end
			end

			local matchedByPattern: { [string]: boolean } = {}
			if patternPropertiesList ~= nil then
				for _, objKey in ipairs(objKeys) do
					for _, entry in ipairs(patternPropertiesList) do
						if regexMatcher.test(entry.compiled, objKey) then
							matchedByPattern[objKey] = true
							appendIssues(
								issues,
								runNode(
									entry.node,
									tbl[objKey],
									appendPath(path, objKey),
									activeDepth
								)
							)
						end
					end
				end
			end

			if additionalBool == false or additionalNode ~= nil then
				for _, objKey in ipairs(objKeys) do
					local inProperties = propertiesMap ~= nil and propertiesMap[objKey] ~= nil
					if not inProperties and not matchedByPattern[objKey] then
						if additionalBool == false then
							table.insert(
								issues,
								issue.makeIssue(
									appendPath(path, objKey),
									"unrecognized_keys",
									"additionalProperties",
									additionalLoc,
									"is not allowed"
								)
							)
						elseif additionalNode ~= nil then
							appendIssues(
								issues,
								runNode(
									additionalNode,
									tbl[objKey],
									appendPath(path, objKey),
									activeDepth
								)
							)
						end
					end
				end
			end

			if propertyNamesBool == false or propertyNamesNode ~= nil then
				for _, objKey in ipairs(objKeys) do
					if propertyNamesBool == false then
						table.insert(
							issues,
							issue.makeIssue(
								appendPath(path, objKey),
								"invalid_type",
								"propertyNames",
								propertyNamesLoc,
								"property name is not allowed"
							)
						)
					elseif propertyNamesNode ~= nil then
						appendIssues(
							issues,
							runNode(
								propertyNamesNode,
								objKey,
								appendPath(path, objKey),
								activeDepth
							)
						)
					end
				end
			end
		end

		if hasArrayChecks then
			local arrayCount = jsonValue.inspectArray(value)
			if arrayCount ~= nil then
				local arr = value :: { [number]: unknown }

				if minItems ~= nil and arrayCount < minItems then
					table.insert(
						issues,
						issue.makeIssue(
							path,
							"too_small",
							"minItems",
							minItemsLoc,
							"must contain at least " .. formatCount(minItems, "item", "items")
						)
					)
				end

				if maxItems ~= nil and arrayCount > maxItems then
					table.insert(
						issues,
						issue.makeIssue(
							path,
							"too_big",
							"maxItems",
							maxItemsLoc,
							"must contain at most " .. formatCount(maxItems, "item", "items")
						)
					)
				end

				if uniqueItems and arrayCount > 1 then
					local dupFirst: number? = nil
					local dupSecond: number? = nil
					for i = 1, arrayCount - 1 do
						for j = i + 1, arrayCount do
							if jsonValue.jsonEqual(arr[i], arr[j]) then
								dupFirst = i
								dupSecond = j
								break
							end
						end
						if dupFirst ~= nil then
							break
						end
					end
					if dupFirst ~= nil and dupSecond ~= nil then
						table.insert(
							issues,
							issue.makeIssue(
								path,
								"not_unique",
								"uniqueItems",
								uniqueItemsLoc,
								"must contain unique items (duplicate at indices "
									.. tostring(dupFirst)
									.. " and "
									.. tostring(dupSecond)
									.. ")"
							)
						)
					end
				end

				local prefixCount = 0
				if prefixNodes ~= nil then
					prefixCount = #prefixNodes
					local limit = math.min(arrayCount, prefixCount)
					for idx = 1, limit do
						appendIssues(
							issues,
							runNode(prefixNodes[idx], arr[idx], appendPath(path, idx), activeDepth)
						)
					end
				end

				if itemsBool == false or itemsNode ~= nil then
					for idx = prefixCount + 1, arrayCount do
						if itemsBool == false then
							table.insert(
								issues,
								issue.makeIssue(
									appendPath(path, idx),
									"invalid_type",
									"items",
									itemsLoc,
									"is not allowed"
								)
							)
						elseif itemsNode ~= nil then
							appendIssues(
								issues,
								runNode(itemsNode, arr[idx], appendPath(path, idx), activeDepth)
							)
						end
					end
				end

				if containsNode ~= nil then
					local foundMatch = false
					for idx = 1, arrayCount do
						local itemIssues =
							runNode(containsNode, arr[idx], appendPath(path, idx), activeDepth)
						if #itemIssues == 0 then
							foundMatch = true
							break
						end
					end
					if not foundMatch then
						table.insert(
							issues,
							issue.makeIssue(
								path,
								"invalid_contains",
								"contains",
								containsLoc,
								"must contain at least one matching item"
							)
						)
					end
				end
			end
		end

		if allOfNodes ~= nil then
			for _, branchNode in ipairs(allOfNodes) do
				appendIssues(issues, runNode(branchNode, value, path, activeDepth))
			end
		end

		if anyOfNodes ~= nil then
			local matchedAny = false
			local branchErrors: { { Issue } } = {}
			for idx, branchNode in ipairs(anyOfNodes) do
				local branchIssues = runNode(branchNode, value, path, activeDepth)
				if #branchIssues == 0 then
					matchedAny = true
					break
				end
				branchErrors[idx] = branchIssues
			end
			if not matchedAny then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_union",
						"anyOf",
						anyOfLoc,
						"did not match any union option",
						branchErrors
					)
				)
			end
		end

		if oneOfNodes ~= nil then
			local matchedLocations: { string } = {}
			local branchErrors: { { Issue } } = {}
			for idx, branchNode in ipairs(oneOfNodes) do
				local branchIssues = runNode(branchNode, value, path, activeDepth)
				if #branchIssues == 0 then
					table.insert(matchedLocations, branchNode.location)
				else
					branchErrors[idx] = branchIssues
				end
			end
			if #matchedLocations == 0 then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_union",
						"oneOf",
						oneOfLoc,
						"did not match any oneOf option",
						branchErrors
					)
				)
			elseif #matchedLocations > 1 then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_union",
						"oneOf",
						oneOfLoc,
						"must match exactly one option, but matched "
							.. table.concat(matchedLocations, ", ")
					)
				)
			end
		end

		if notNode ~= nil then
			local notIssues = runNode(notNode, value, path, activeDepth)
			if #notIssues == 0 then
				table.insert(
					issues,
					issue.makeIssue(
						path,
						"invalid_not",
						"not",
						notLoc,
						"must not match disallowed schema"
					)
				)
			end
		end

		if ifNode ~= nil then
			local ifIssues = runNode(ifNode, value, path, activeDepth)
			if #ifIssues == 0 then
				if thenNode ~= nil then
					appendIssues(issues, runNode(thenNode, value, path, activeDepth))
				end
			else
				if elseNode ~= nil then
					appendIssues(issues, runNode(elseNode, value, path, activeDepth))
				end
			end
		end

		activeDepth[node] = prevDepth
		return issues
	end

	return node
end

local function fromJsonSchema(
	document: JsonSchemaDocument,
	options: FromJsonSchemaOptions?
): Schema<any>
	local registry = jsonSchemaRegistry.createRegistry(document, options)
	local state: CompilerState = {
		registry = registry,
		nodeCache = {},
	}

	local rootNode = compileSchema(document, registry.rootResource, {}, state)

	local definition: JsonSchema
	if type(document) == "boolean" then
		definition = if document then {} else { ["not"] = {} }
	else
		definition = document :: JsonSchema
	end

	return schemaBase.makeSchema(definition, function(value: unknown): { Issue }
		return runNode(rootNode, value, {}, {})
	end, function(value: unknown): any
		return value
	end)
end

return fromJsonSchema
