--!strict

local jsonPointer = require("./json_pointer")
local jsonValue = require("./json_value")
local types = require("./types")

type FromJsonSchemaOptions = types.FromJsonSchemaOptions
type JsonSchema = types.JsonSchema
type JsonSchemaDocument = types.JsonSchemaDocument

export type SchemaResource = {
	root: JsonSchemaDocument,
	baseUri: string,
	isRoot: boolean,
}

export type SchemaRegistry = {
	rootResource: SchemaResource,
	byUri: { [string]: SchemaResource },
	byTable: { [{ [any]: any }]: SchemaResource },
}

local SINGLE_SUBSCHEMA_KEYWORDS = {
	"additionalProperties",
	"propertyNames",
	"items",
	"contains",
	"not",
	"if",
	"then",
	"else",
}

local MAP_SUBSCHEMA_KEYWORDS = {
	"properties",
	"patternProperties",
	"$defs",
}

local ARRAY_SUBSCHEMA_KEYWORDS = {
	"prefixItems",
	"allOf",
	"anyOf",
	"oneOf",
}

local function schemaError(location: string, detail: string): never
	error("Schema error at " .. location .. ": " .. detail, 0)
end

local function validateIdValue(rawId: unknown, location: string): string
	if type(rawId) ~= "string" then
		error("Schema error at " .. location .. ': "$id" must be a non-empty string', 0)
	end
	if #rawId == 0 then
		error("Schema error at " .. location .. ': "$id" must be a non-empty string', 0)
	end
	if string.find(rawId, "#", 1, true) ~= nil then
		error("Schema error at " .. location .. ': "$id" must not contain a "#" fragment', 0)
	end
	return rawId
end

local function sortedKeys(tbl: { [string]: any }): { string }
	local keys: { string } = {}
	for key in pairs(tbl) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function registerResource(
	registry: SchemaRegistry,
	resource: SchemaResource,
	location: string
): ()
	if resource.baseUri ~= "" then
		local existing = registry.byUri[resource.baseUri]
		if existing ~= nil and existing.root ~= resource.root then
			schemaError(location, 'duplicate "$id" "' .. resource.baseUri .. '"')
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
	visited: { [{ [any]: any }]: boolean }
): ()
	if not jsonValue.isPlainObject(node) then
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
		local idLoc = jsonPointer.formatLocation(
			enclosingResource.baseUri,
			enclosingResource.isRoot,
			jsonPointer.appendSegment(segments, "$id")
		)
		local rawId = validateIdValue(tbl["$id"], idLoc)
		local resolvedUri = jsonPointer.resolveUri(enclosingResource.baseUri, rawId)
		local embedded: SchemaResource = {
			root = tbl,
			baseUri = resolvedUri,
			isRoot = false,
		}
		registerResource(registry, embedded, idLoc)
		activeResource = embedded
		activeSegments = {}
	end

	for _, keyword in ipairs(SINGLE_SUBSCHEMA_KEYWORDS) do
		local child = tbl[keyword]
		if child ~= nil then
			scanEmbeddedIds(
				registry,
				child,
				activeResource,
				jsonPointer.appendSegment(activeSegments, keyword),
				false,
				visited
			)
		end
	end

	for _, keyword in ipairs(MAP_SUBSCHEMA_KEYWORDS) do
		local childMap = tbl[keyword]
		if jsonValue.isPlainObject(childMap) then
			local mapTbl = childMap :: { [string]: any }
			local kwSegments = jsonPointer.appendSegment(activeSegments, keyword)
			for _, key in ipairs(sortedKeys(mapTbl)) do
				scanEmbeddedIds(
					registry,
					mapTbl[key],
					activeResource,
					jsonPointer.appendSegment(kwSegments, key),
					false,
					visited
				)
			end
		end
	end

	for _, keyword in ipairs(ARRAY_SUBSCHEMA_KEYWORDS) do
		local childArr = tbl[keyword]
		local count = jsonValue.inspectArray(childArr)
		if count ~= nil then
			local arrTbl = childArr :: { [number]: any }
			local kwSegments = jsonPointer.appendSegment(activeSegments, keyword)
			for idx = 1, count do
				scanEmbeddedIds(
					registry,
					arrTbl[idx],
					activeResource,
					jsonPointer.appendSegment(kwSegments, tostring(idx - 1)),
					false,
					visited
				)
			end
		end
	end
end

local function createRegistry(
	rootDoc: JsonSchemaDocument,
	options: FromJsonSchemaOptions?
): SchemaRegistry
	if type(rootDoc) ~= "boolean" and not jsonValue.isPlainObject(rootDoc) then
		schemaError("#", "schema must be a boolean or an object")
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
		scanEmbeddedIds(registry, rootDoc, rootResource, {}, true, {})
	end

	if options ~= nil then
		if not jsonValue.isPlainObject(options) then
			error("Schema error: options must be an object", 0)
		end
		for key in pairs(options :: { [string]: any }) do
			if key ~= "documents" then
				error('Schema error: unknown option "' .. key .. '"', 0)
			end
		end

		local docs = options.documents
		if docs ~= nil then
			local count = jsonValue.inspectArray(docs)
			if count == nil then
				error("Schema error: options.documents must be an array of schema objects", 0)
			end

			for idx = 1, count do
				local extDoc = docs[idx]
				local docLabel = "options.documents[" .. tostring(idx) .. "]"
				if not jsonValue.isPlainObject(extDoc) then
					error("Schema error: " .. docLabel .. " must be a schema object", 0)
				end

				local rawExtId = extDoc["$id"]
				if rawExtId == nil then
					error(
						"Schema error: " .. docLabel .. ' must define a non-empty string "$id"',
						0
					)
				end
				local extId = validateIdValue(rawExtId, docLabel .. "/$id")
				local extResource: SchemaResource = {
					root = extDoc,
					baseUri = extId,
					isRoot = false,
				}
				registerResource(registry, extResource, docLabel .. "/$id")
				scanEmbeddedIds(registry, extDoc, extResource, {}, true, {})
			end
		end
	end

	return registry
end

local function resolveReference(
	registry: SchemaRegistry,
	currentResource: SchemaResource,
	refStr: string,
	refLocation: string
): (SchemaResource, JsonSchemaDocument, { string })
	local uriPart, fragmentPart = jsonPointer.splitRef(refStr)

	local targetResource: SchemaResource
	if uriPart == "" then
		targetResource = currentResource
	else
		local resolvedUri = jsonPointer.resolveUri(currentResource.baseUri, uriPart)
		local found = registry.byUri[resolvedUri]
		if found == nil then
			schemaError(refLocation, 'unresolved reference "' .. refStr .. '"')
		end
		targetResource = found
	end

	local ok, targetVal, targetSegments, errDetail =
		jsonPointer.resolvePointer(targetResource.root, fragmentPart)
	if not ok then
		schemaError(
			refLocation,
			'unresolved reference "' .. refStr .. '" (' .. (errDetail or "invalid pointer") .. ")"
		)
	end

	if type(targetVal) ~= "boolean" and not jsonValue.isPlainObject(targetVal) then
		schemaError(refLocation, 'reference "' .. refStr .. '" does not resolve to a schema')
	end

	if type(targetVal) == "table" then
		local embedded = registry.byTable[targetVal :: { [any]: any }]
		if embedded ~= nil then
			return embedded, embedded.root, {}
		end
	end

	return targetResource, targetVal :: JsonSchemaDocument, targetSegments
end

return {
	createRegistry = createRegistry,
	resolveReference = resolveReference,
}
