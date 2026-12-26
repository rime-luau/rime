--!strict

local issue = require("./issue")
local annotations = require("./json_schema/annotations")
local arrays = require("./json_schema/arrays")
local combinators = require("./json_schema/combinators")
local conditionals = require("./json_schema/conditionals")
local context = require("./json_schema/context")
local numbers = require("./json_schema/numbers")
local objects = require("./json_schema/objects")
local pointer = require("./json_schema/pointer")
local refs = require("./json_schema/refs")
local strings = require("./json_schema/strings")
local valueTypes = require("./json_schema/types")
local value = require("./json_schema/value")
local schemaBase = require("./schema")
local types = require("./types")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledNode = context.CompiledNode
type CompilerState = context.CompilerState
type FromJsonSchemaOptions = types.FromJsonSchemaOptions
type Issue = types.Issue
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment
type Schema<T> = types.Schema<T>
type SchemaResource = context.SchemaResource
type SubschemaLayout = context.SubschemaLayout

local KEYWORD_FAMILIES: { KeywordFamily } = {
	annotations,
	refs.family,
	valueTypes,
	strings,
	numbers,
	objects,
	arrays,
	combinators,
	conditionals,
}

local KNOWN_KEYWORDS: { [string]: boolean } = {}
local SUBSCHEMA_LAYOUT: SubschemaLayout = {
	single = {},
	map = {},
	array = {},
}

for _, family in ipairs(KEYWORD_FAMILIES) do
	for _, keyword in ipairs(family.keywords) do
		KNOWN_KEYWORDS[keyword] = true
	end
	if family.subschemas ~= nil then
		for keyword, kind in pairs(family.subschemas) do
			if kind == "single" then
				table.insert(SUBSCHEMA_LAYOUT.single, keyword)
			elseif kind == "map" then
				table.insert(SUBSCHEMA_LAYOUT.map, keyword)
			elseif kind == "array" then
				table.insert(SUBSCHEMA_LAYOUT.array, keyword)
			end
		end
	end
end

local function hasAnyKeyword(doc: JsonSchema, keywords: { string }): boolean
	for _, keyword in ipairs(keywords) do
		if doc[keyword] ~= nil then
			return true
		end
	end
	return false
end

local function validateAlwaysTrue(
	_input: unknown,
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
	local activeResource, activeSegments =
		refs.resolveActiveResource(state.registry, rawSchema, resource, segments)

	local pointerKey = issue.makeSchemaPath(activeSegments)
	local resourceCache = refs.getOrCreateResourceCache(state, activeResource)
	local cached = resourceCache[pointerKey]
	if cached ~= nil then
		return cached
	end

	local nodeLocation =
		pointer.formatLocation(activeResource.baseUri, activeResource.isRoot, activeSegments)

	if type(rawSchema) == "boolean" then
		local boolNode: CompiledNode = {
			location = nodeLocation,
			validate = if rawSchema
				then validateAlwaysTrue
				else function(
					_input: unknown,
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

	if not value.isPlainObject(rawSchema) then
		context.schemaError(nodeLocation, "schema must be a boolean or an object")
	end

	local node: CompiledNode = {
		location = nodeLocation,
		validate = nil,
	}
	-- Register placeholder before compiling children or resolving $ref to break recursive cycles.
	resourceCache[pointerKey] = node

	local doc = rawSchema :: JsonSchema

	local function kwSegments(keyword: string): { string }
		return pointer.appendSegment(activeSegments, keyword)
	end

	local function kwLocation(keyword: string): string
		return pointer.formatLocation(
			activeResource.baseUri,
			activeResource.isRoot,
			kwSegments(keyword)
		)
	end

	for _, key in ipairs(context.sortedKeys(doc)) do
		if not KNOWN_KEYWORDS[key] and string.sub(key, 1, 2) ~= "x-" then
			context.schemaError(kwLocation(key), 'unknown keyword "' .. key .. '"')
		end
	end

	local ctx: CompileContext = {
		doc = doc,
		resource = activeResource,
		segments = activeSegments,
		state = state,
		kwSegments = kwSegments,
		kwLocation = kwLocation,
		compileSchema = compileSchema,
	}

	local checks: { CheckFn } = {}
	for _, family in ipairs(KEYWORD_FAMILIES) do
		if hasAnyKeyword(doc, family.keywords) then
			local check = family.compile(ctx)
			if check ~= nil then
				table.insert(checks, check)
			end
		end
	end

	if #checks == 0 then
		node.validate = validateAlwaysTrue
	else
		node.validate = function(
			input: unknown,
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
			for _, check in ipairs(checks) do
				check(input, path, activeDepth, issues)
			end

			activeDepth[node] = prevDepth
			return issues
		end
	end

	return node
end

local function fromJsonSchema(
	document: JsonSchemaDocument,
	options: FromJsonSchemaOptions?
): Schema<any>
	local registry = refs.createRegistry(document, options, SUBSCHEMA_LAYOUT)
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

	return schemaBase.makeSchema(definition, function(input: unknown): { Issue }
		return context.runNode(rootNode, input, {}, {})
	end, function(input: unknown): any
		return input
	end)
end

return fromJsonSchema
