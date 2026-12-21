--!strict

local context = require("./context")
local pointer = require("./pointer")
local types = require("../types")
local uri = require("./uri")
local value = require("./value")

type FromJsonSchemaOptions = types.FromJsonSchemaOptions
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument
type SchemaRegistry = context.SchemaRegistry
type SchemaResource = context.SchemaResource
type SubschemaLayout = context.SubschemaLayout

local function validateIdValue(rawId: unknown, location: string): string
	if type(rawId) ~= "string" or #rawId == 0 then
		error("Schema error at " .. location .. ': "$id" must be a non-empty string', 0)
	end
	if string.find(rawId, "#", 1, true) ~= nil then
		error("Schema error at " .. location .. ': "$id" must not contain a "#" fragment', 0)
	end
	return rawId
end

local function registerResource(
	registry: SchemaRegistry,
	resource: SchemaResource,
	location: string
): ()
	if resource.baseUri ~= "" then
		local existing = registry.byUri[resource.baseUri]
		if existing ~= nil and existing.root ~= resource.root then
			context.schemaError(location, 'duplicate "$id" "' .. resource.baseUri .. '"')
		end
		registry.byUri[resource.baseUri] = resource
	end
	if type(resource.root) == "table" then
		registry.byTable[resource.root :: { [any]: any }] = resource
	end
end

local function scanEmbeddedIds(
	registry: SchemaRegistry,
	node: unknown,
	enclosingResource: SchemaResource,
	segments: { string },
	isResourceRoot: boolean,
	visited: { [{ [any]: any }]: boolean },
	layout: SubschemaLayout
): ()
	if not value.isPlainObject(node) then
		return
	end

	local tbl = node :: JsonSchema
	if visited[tbl] then
		return
	end
	visited[tbl] = true

	local activeResource = enclosingResource
	local activeSegments = segments

	if not isResourceRoot and tbl["$id"] ~= nil then
		local idLoc = pointer.formatLocation(
			enclosingResource.baseUri,
			enclosingResource.isRoot,
			pointer.appendSegment(segments, "$id")
		)
		local rawId = validateIdValue(tbl["$id"], idLoc)
		local resolvedUri = uri.resolveUri(enclosingResource.baseUri, rawId)
		local embedded: SchemaResource = {
			root = tbl,
			baseUri = resolvedUri,
			isRoot = false,
		}
		registerResource(registry, embedded, idLoc)
		activeResource = embedded
		activeSegments = {}
	end

	for _, keyword in ipairs(layout.single) do
		local child = tbl[keyword]
		if child ~= nil then
			scanEmbeddedIds(
				registry,
				child,
				activeResource,
				pointer.appendSegment(activeSegments, keyword),
				false,
				visited,
				layout
			)
		end
	end

	for _, keyword in ipairs(layout.map) do
		local childMap = tbl[keyword]
		if value.isPlainObject(childMap) then
			local mapTbl = childMap :: { [string]: any }
			local kwSegments = pointer.appendSegment(activeSegments, keyword)
			for _, key in ipairs(context.sortedKeys(mapTbl)) do
				scanEmbeddedIds(
					registry,
					mapTbl[key],
					activeResource,
					pointer.appendSegment(kwSegments, key),
					false,
					visited,
					layout
				)
			end
		end
	end

	for _, keyword in ipairs(layout.array) do
		local childArr = tbl[keyword]
		local count = value.inspectArray(childArr)
		if count ~= nil then
			local arrTbl = childArr :: { [number]: any }
			local kwSegments = pointer.appendSegment(activeSegments, keyword)
			for idx = 1, count do
				scanEmbeddedIds(
					registry,
					arrTbl[idx],
					activeResource,
					pointer.appendSegment(kwSegments, tostring(idx - 1)),
					false,
					visited,
					layout
				)
			end
		end
	end
end

local function registerUriAlias(
	registry: SchemaRegistry,
	aliasUri: string,
	resource: SchemaResource,
	location: string
): ()
	local existing = registry.byUri[aliasUri]
	if existing ~= nil and existing.root ~= resource.root then
		context.schemaError(location, 'duplicate "$id" "' .. aliasUri .. '"')
	end
	registry.byUri[aliasUri] = resource
end

local function registerExternalDocuments(
	registry: SchemaRegistry,
	docs: unknown,
	layout: SubschemaLayout
): ()
	local count = value.inspectArray(docs)
	if count ~= nil then
		local docList = docs :: { JsonSchema }
		for idx = 1, count do
			local extDoc = docList[idx]
			local docLabel = "options.documents[" .. tostring(idx) .. "]"
			if not value.isPlainObject(extDoc) then
				error("Schema error: " .. docLabel .. " must be a schema object", 0)
			end

			local rawExtId = extDoc["$id"]
			if rawExtId == nil then
				error("Schema error: " .. docLabel .. ' must define a non-empty string "$id"', 0)
			end
			local extId = validateIdValue(rawExtId, docLabel .. "/$id")
			local extResource: SchemaResource = {
				root = extDoc,
				baseUri = extId,
				isRoot = false,
			}
			registerResource(registry, extResource, docLabel .. "/$id")
			scanEmbeddedIds(registry, extDoc, extResource, {}, true, {}, layout)
		end
		return
	end

	if not value.isPlainObject(docs) then
		error("Schema error: options.documents must be an array or URI map of schemas", 0)
	end

	local docMap = docs :: { [string]: any }
	for _, retrievalUri in ipairs(context.sortedKeys(docMap)) do
		local docLabel = 'options.documents["' .. retrievalUri .. '"]'
		local validRetrievalUri = validateIdValue(retrievalUri, docLabel)
		local rawExtDoc: unknown = docMap[retrievalUri]
		local extDoc: JsonSchemaDocument = false
		local extTbl: JsonSchema? = nil
		local baseUri = validRetrievalUri

		if type(rawExtDoc) == "boolean" then
			extDoc = rawExtDoc
		elseif value.isPlainObject(rawExtDoc) then
			local tbl = rawExtDoc :: JsonSchema
			extTbl = tbl
			extDoc = tbl
			local rawExtId = tbl["$id"]
			if rawExtId ~= nil then
				local extId = validateIdValue(rawExtId, docLabel .. "/$id")
				baseUri = uri.resolveUri(validRetrievalUri, extId)
			end
		else
			error("Schema error: " .. docLabel .. " must be a boolean or a schema object", 0)
		end

		local extResource: SchemaResource = {
			root = extDoc,
			baseUri = baseUri,
			isRoot = false,
		}
		registerResource(registry, extResource, docLabel .. "/$id")
		if validRetrievalUri ~= baseUri then
			registerUriAlias(registry, validRetrievalUri, extResource, docLabel)
		end
		if extTbl ~= nil then
			scanEmbeddedIds(registry, extTbl, extResource, {}, true, {}, layout)
		end
	end
end

local function createRegistry(
	rootDoc: JsonSchemaDocument,
	options: FromJsonSchemaOptions?,
	layout: SubschemaLayout
): SchemaRegistry
	if type(rootDoc) ~= "boolean" and not value.isPlainObject(rootDoc) then
		context.schemaError("#", "schema must be a boolean or an object")
	end

	local rootBaseUri = ""
	if type(rootDoc) == "table" then
		local rawId = (rootDoc :: JsonSchema)["$id"]
		if rawId ~= nil then
			rootBaseUri = validateIdValue(rawId, "#/$id")
		end
	end

	local rootResource: SchemaResource = {
		root = rootDoc,
		baseUri = rootBaseUri,
		isRoot = true,
	}

	local registry: SchemaRegistry = {
		rootResource = rootResource,
		byUri = {},
		byTable = {},
	}

	registerResource(registry, rootResource, "#/$id")
	if type(rootDoc) == "table" then
		scanEmbeddedIds(registry, rootDoc, rootResource, {}, true, {}, layout)
	end

	if options ~= nil then
		if not value.isPlainObject(options) then
			error("Schema error: options must be an object", 0)
		end
		for key in pairs(options :: { [string]: any }) do
			if key ~= "documents" then
				error('Schema error: unknown option "' .. key .. '"', 0)
			end
		end

		if options.documents ~= nil then
			registerExternalDocuments(registry, options.documents, layout)
		end
	end

	return registry
end

return {
	createRegistry = createRegistry,
}
