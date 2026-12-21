--!strict

local context = require("./context")
local pointer = require("./pointer")
local registryMod = require("./registry")
local types = require("../types")
local uri = require("./uri")
local value = require("./value")

type ActiveDepth = context.ActiveDepth
type CheckFn = context.CheckFn
type CompileContext = context.CompileContext
type CompiledNode = context.CompiledNode
type CompilerState = context.CompilerState
type Issue = types.Issue
type JsonSchemaDocument = types.JsonSchemaDocument
type KeywordFamily = context.KeywordFamily
type PathSegment = types.PathSegment
type SchemaRegistry = context.SchemaRegistry
type SchemaResource = context.SchemaResource

local function resolveReference(
	registry: SchemaRegistry,
	currentResource: SchemaResource,
	refStr: string,
	refLocation: string
): (SchemaResource, JsonSchemaDocument, { string })
	local uriPart, fragmentPart = uri.splitRef(refStr)

	local targetResource: SchemaResource
	if uriPart == "" then
		targetResource = currentResource
	else
		local resolvedUri = uri.resolveUri(currentResource.baseUri, uriPart)
		local found = registry.byUri[resolvedUri]
		if found == nil then
			context.schemaError(refLocation, 'unresolved reference "' .. refStr .. '"')
		end
		targetResource = found
	end

	local ok, targetVal, targetSegments, errDetail =
		pointer.resolvePointer(targetResource.root, fragmentPart)
	if not ok then
		context.schemaError(
			refLocation,
			'unresolved reference "' .. refStr .. '" (' .. (errDetail or "invalid pointer") .. ")"
		)
	end

	if type(targetVal) ~= "boolean" and not value.isPlainObject(targetVal) then
		context.schemaError(
			refLocation,
			'reference "' .. refStr .. '" does not resolve to a schema'
		)
	end

	if type(targetVal) == "table" then
		local embedded = registry.byTable[targetVal :: { [any]: any }]
		if embedded ~= nil then
			return embedded, embedded.root, {}
		end
	end

	return targetResource, targetVal :: JsonSchemaDocument, targetSegments
end

local function resolveActiveResource(
	registry: SchemaRegistry,
	rawSchema: unknown,
	resource: SchemaResource,
	segments: { string }
): (SchemaResource, { string })
	if type(rawSchema) == "table" then
		local embedded = registry.byTable[rawSchema :: { [any]: any }]
		if embedded ~= nil and embedded ~= resource then
			return embedded, {}
		end
	end
	return resource, segments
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

local function compileRefs(ctx: CompileContext): CheckFn?
	local doc = ctx.doc

	if doc["$defs"] ~= nil then
		local defsLoc = ctx.kwLocation("$defs")
		if not value.isPlainObject(doc["$defs"]) then
			context.schemaError(defsLoc, '"$defs" must be an object mapping names to schemas')
		end
		local defsTbl = doc["$defs"] :: { [string]: unknown }
		local defsSegs = ctx.kwSegments("$defs")
		for _, defName in ipairs(context.sortedKeys(defsTbl)) do
			ctx.compileSchema(
				defsTbl[defName],
				ctx.resource,
				pointer.appendSegment(defsSegs, defName),
				ctx.state
			)
		end
	end

	if doc["$ref"] == nil then
		return nil
	end

	local refLoc = ctx.kwLocation("$ref")
	local rawRef = doc["$ref"]
	if type(rawRef) ~= "string" then
		error("Schema error at " .. refLoc .. ': "$ref" must be a string', 0)
	end

	local targetResource, targetRaw, targetSegments =
		resolveReference(ctx.state.registry, ctx.resource, rawRef, refLoc)
	local refNode = ctx.compileSchema(targetRaw, targetResource, targetSegments, ctx.state)

	return function(
		input: unknown,
		path: { PathSegment },
		activeDepth: ActiveDepth,
		issues: { Issue }
	): ()
		context.appendIssues(issues, context.runNode(refNode, input, path, activeDepth))
	end
end

local family: KeywordFamily = {
	keywords = { "$defs", "$ref" },
	subschemas = { ["$defs"] = "map" },
	compile = compileRefs,
}

return {
	createRegistry = registryMod.createRegistry,
	resolveReference = resolveReference,
	resolveActiveResource = resolveActiveResource,
	getOrCreateResourceCache = getOrCreateResourceCache,
	family = family,
}
